"""
db.py — the ONLY place that talks to SQL Server.

Every other module calls the small helpers below:

    query(sql, params)       -> list of dict rows
    query_one(sql, params)   -> one dict row (or None)
    execute(sql, params)     -> number of affected rows
    call_proc_sets(sql, p)   -> list of result sets (for procs that return several)

Rows come back as plain dicts with JSON-friendly values
(dates -> 'YYYY-MM-DD', Decimal -> float) so Flask can return them directly.

Connection settings are read from backend/.env (see .env.example).
"""

import datetime
import decimal
import os
import re
from contextlib import contextmanager
from pathlib import Path

import pyodbc
from dotenv import load_dotenv

load_dotenv(Path(__file__).with_name(".env"))

# Drivers we know how to use, best first. The first one installed on this PC wins
# unless DB_DRIVER is set explicitly in .env.
PREFERRED_DRIVERS = [
    "ODBC Driver 18 for SQL Server",
    "ODBC Driver 17 for SQL Server",
    "ODBC Driver 13 for SQL Server",
    "SQL Server Native Client 11.0",
    "SQL Server",
]


class DatabaseError(Exception):
    """A database problem with a message that is safe to show in the UI."""

    def __init__(self, message, status=400):
        super().__init__(message)
        self.message = message
        self.status = status


def settings():
    return {
        "server": os.getenv("DB_SERVER", "localhost"),
        "database": os.getenv("DB_NAME", "LibraryManagement"),
        "driver": os.getenv("DB_DRIVER", "").strip() or pick_driver(),
        "trusted": os.getenv("DB_TRUSTED_CONNECTION", "yes").lower() in ("yes", "true", "1"),
        "user": os.getenv("DB_USER", ""),
        "password": os.getenv("DB_PASSWORD", ""),
    }


def pick_driver():
    installed = pyodbc.drivers()
    for name in PREFERRED_DRIVERS:
        if name in installed:
            return name
    raise DatabaseError(
        "No SQL Server ODBC driver found. Install 'ODBC Driver 18 for SQL Server' "
        "(see README, section 'Install the ODBC driver').", 500)


def connection_string(database=None, server=None):
    s = settings()
    parts = [
        f"DRIVER={{{s['driver']}}}",
        f"SERVER={server or s['server']}",
        f"DATABASE={database or s['database']}",
        "APP=Librora",
    ]
    if s["trusted"]:
        parts.append("Trusted_Connection=yes")          # Windows Authentication
    else:
        parts.append(f"UID={s['user']}")                # SQL Server Authentication
        parts.append(f"PWD={s['password']}")
    # Driver 18 encrypts by default; a local dev server uses a self-signed
    # certificate, so we trust it. Harmless for older drivers.
    if "18" in s["driver"] or "17" in s["driver"]:
        parts.append("Encrypt=yes" if "18" in s["driver"] else "Encrypt=no")
        parts.append("TrustServerCertificate=yes")
    return ";".join(parts) + ";"


@contextmanager
def get_connection(autocommit=True, database=None, server=None, timeout=10):
    try:
        conn = pyodbc.connect(connection_string(database, server), autocommit=autocommit, timeout=timeout)
    except pyodbc.Error as exc:
        raise DatabaseError(
            "Cannot connect to SQL Server. Check that the SQL Server service is running "
            f"and that backend/.env has the right DB_SERVER. Details: {clean_error(exc)}", 503)
    try:
        yield conn
    finally:
        conn.close()


# ---------------------------------------------------------------------------
# Value conversion
# ---------------------------------------------------------------------------
def to_json_value(value):
    if isinstance(value, (datetime.datetime,)):
        return value.isoformat(sep=" ", timespec="seconds")
    if isinstance(value, datetime.date):
        return value.isoformat()
    if isinstance(value, decimal.Decimal):
        return float(value)
    if isinstance(value, bytes):
        return value.hex()
    return value


def rows_to_dicts(cursor):
    if cursor.description is None:
        return []
    cols = [c[0] for c in cursor.description]
    return [{c: to_json_value(v) for c, v in zip(cols, row)} for row in cursor.fetchall()]


def clean_error(exc):
    """Turn a pyodbc error into a short human sentence.
    '[42000] [Microsoft][ODBC Driver 18 for SQL Server][SQL Server]Member not found. (50001) (SQLExecDirectW)'
       -> 'Member not found.'
    """
    text = str(exc.args[1] if len(exc.args) > 1 else exc)
    m = re.search(r"\[SQL Server\]([^\[]*?)\s*\(\d+\)", text)
    if m:
        return m.group(1).strip()
    return re.sub(r"\[[^\]]*\]", "", text).replace("(SQLExecDirectW)", "").strip()


def translate(exc):
    """Map well-known SQL Server errors to friendly API errors."""
    text = str(exc)
    if "2627" in text or "2601" in text or "UNIQUE KEY" in text:
        if "Email" in text:
            return DatabaseError("A member with this email already exists.", 409)
        if "ISBN" in text:
            return DatabaseError("A book with this ISBN already exists.", 409)
        if "Categories_Name" in text:
            return DatabaseError("A category with this name already exists.", 409)
        return DatabaseError("This record already exists.", 409)
    if "547" in text and "REFERENCE" in text:
        return DatabaseError("This record is still used by other records, so it cannot be deleted.", 409)
    if "547" in text and "CHECK" in text:
        return DatabaseError(f"The data breaks a validation rule: {clean_error(exc)}", 400)
    if re.search(r"\(500\d\d\)", text):
        return DatabaseError(clean_error(exc), 400)       # our own THROW 50001.. errors
    return DatabaseError(f"Database error: {clean_error(exc)}", 500)


# ---------------------------------------------------------------------------
# Public helpers
# ---------------------------------------------------------------------------
def query(sql, params=()):
    with get_connection() as conn:
        try:
            cur = conn.cursor()
            cur.execute(sql, params)
            return rows_to_dicts(cur)
        except pyodbc.Error as exc:
            raise translate(exc)


def query_one(sql, params=()):
    rows = query(sql, params)
    return rows[0] if rows else None


def execute(sql, params=()):
    with get_connection() as conn:
        try:
            cur = conn.cursor()
            cur.execute(sql, params)
            return cur.rowcount
        except pyodbc.Error as exc:
            raise translate(exc)


def call_proc_sets(sql, params=()):
    """Run a stored procedure that returns several result sets."""
    with get_connection() as conn:
        try:
            cur = conn.cursor()
            cur.execute(sql, params)
            sets = []
            while True:
                if cur.description is not None:
                    sets.append(rows_to_dicts(cur))
                if not cur.nextset():
                    break
            return sets
        except pyodbc.Error as exc:
            raise translate(exc)


def exec_proc(name, **params):
    """Build 'EXEC dbo.proc @A = ?, @B = ?' leaving out parameters that are None,
    so the procedure's own defaults (NULL) apply. Avoids driver problems with
    binding Python None to typed procedure parameters."""
    used = {k: v for k, v in params.items() if v is not None and v != ""}
    sql = f"EXEC {name} " + ", ".join(f"@{k} = ?" for k in used)
    return sql.strip(), tuple(used.values())


def query_with_columns(sql, params=(), max_rows=500, read_only=False, timeout=15):
    """Used by the SQL Explorer: returns column names + rows (capped).
    read_only=True runs inside a transaction that is always rolled back."""
    with get_connection(autocommit=not read_only) as conn:
        conn.timeout = timeout
        cur = conn.cursor()
        try:
            cur.execute(sql, params)
            # skip leading non-result statements (e.g. SET NOCOUNT)
            while cur.description is None and cur.nextset():
                pass
            if cur.description is None:
                return {"columns": [], "rows": [], "truncated": False}
            cols = [c[0] for c in cur.description]
            raw = cur.fetchmany(max_rows + 1)
            rows = [[to_json_value(v) for v in r] for r in raw[:max_rows]]
            return {"columns": cols, "rows": rows, "truncated": len(raw) > max_rows}
        except pyodbc.Error as exc:
            raise DatabaseError(clean_error(exc), 400)
        finally:
            if read_only:
                conn.rollback()


def health():
    s = settings()
    info = query_one("SELECT @@SERVERNAME AS ServerName, DB_NAME() AS DatabaseName, "
                     "CAST(SERVERPROPERTY('ProductVersion') AS VARCHAR(30)) AS Version, "
                     "CAST(SERVERPROPERTY('Edition') AS VARCHAR(80)) AS Edition")
    info["Driver"] = s["driver"]
    info["Auth"] = "Windows" if s["trusted"] else "SQL Login"
    return info
