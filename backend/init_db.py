"""
init_db.py — one-command database setup (no SSMS needed).

    python init_db.py --detect      find your SQL Server instance and write backend/.env
    python init_db.py --reset       (re)create LibraryManagement from database/schema.sql
    python init_db.py --check       test the connection and print row counts

    python init_db.py --detect --reset   (first-time setup: both steps)

--reset DROPS the LibraryManagement database and rebuilds it with the sample data.
You will be asked to type YES first (add --yes to skip the question).

How it works: schema.sql is split into batches on the 'GO' lines (exactly like
SSMS does) and each batch is sent to SQL Server through pyodbc.
"""

import argparse
import re
import sys
from pathlib import Path

import pyodbc

HERE = Path(__file__).resolve().parent
ENV_FILE = HERE / ".env"
SCHEMA = HERE.parent / "database" / "schema.sql"

CANDIDATE_SERVERS = [
    "localhost",
    r"localhost\SQLEXPRESS",
    r".\SQLEXPRESS",
    r"(localdb)\MSSQLLocalDB",
    r"localhost\MSSQLSERVER01",
]


def windows_instances():
    """Read installed SQL Server instance names from the Windows registry and
    report whether each instance's service is running. Returns server names."""
    found = []
    try:
        import winreg
    except ImportError:
        return found
    for view in (winreg.KEY_WOW64_64KEY, winreg.KEY_WOW64_32KEY):
        try:
            key = winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE,
                                 r"SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL",
                                 0, winreg.KEY_READ | view)
        except OSError:
            continue
        i = 0
        while True:
            try:
                name, _, _ = winreg.EnumValue(key, i)
            except OSError:
                break
            i += 1
            server = "localhost" if name.upper() == "MSSQLSERVER" else f"localhost\\{name}"
            if server not in found:
                found.append(server)
    if found:
        print("SQL Server instances installed on this PC:", ", ".join(found))
        try:
            import subprocess
            out = subprocess.run(["sc", "query", "type=", "service", "state=", "all"],
                                 capture_output=True, text=True).stdout
            for block in out.split("SERVICE_NAME:")[1:]:
                svc = block.split()[0]
                if svc.upper().startswith("MSSQL"):
                    state = "RUNNING" if "RUNNING" in block else "STOPPED"
                    print(f"  service {svc:<28} {state}")
        except Exception:
            pass
    return found


def write_env(server, driver):
    """Create or update backend/.env with the detected server and driver."""
    lines = ENV_FILE.read_text(encoding="utf-8").splitlines() if ENV_FILE.exists() else \
        (HERE / ".env.example").read_text(encoding="utf-8").splitlines()
    values = {"DB_SERVER": server, "DB_DRIVER": driver}
    out, seen = [], set()
    for line in lines:
        key = line.split("=", 1)[0].strip()
        if key in values:
            out.append(f"{key}={values[key]}")
            seen.add(key)
        else:
            out.append(line)
    for k, v in values.items():
        if k not in seen:
            out.append(f"{k}={v}")
    ENV_FILE.write_text("\n".join(out) + "\n", encoding="utf-8")


def detect():
    import db
    drivers = [d for d in db.PREFERRED_DRIVERS if d in pyodbc.drivers()]
    print("ODBC drivers found :", ", ".join(drivers) or "NONE")
    if not drivers:
        print("\n  Install 'ODBC Driver 18 for SQL Server' first (see README).")
        sys.exit(1)
    driver = drivers[0]
    import os
    os.environ["DB_DRIVER"] = driver
    candidates = windows_instances() + [c for c in CANDIDATE_SERVERS]
    candidates = list(dict.fromkeys(candidates))
    for server in candidates:
        print(f"Trying {server:<28}", end=" ", flush=True)
        try:
            with db.get_connection(database="master", server=server, timeout=4) as conn:
                ver = conn.cursor().execute("SELECT CAST(SERVERPROPERTY('ProductVersion') AS VARCHAR(30))").fetchval()
            print(f"OK  (SQL Server {ver})")
            write_env(server, driver)
            os.environ["DB_SERVER"] = server
            print(f"\n  Saved DB_SERVER={server} and DB_DRIVER={driver} to backend/.env")
            return server
        except Exception:
            print("no")
    print("\n  Could not find SQL Server automatically.")
    print("  If a service above is STOPPED: press Win+R, type services.msc, right-click it -> Start.")
    print("  Open SQL Server Configuration Manager or SSMS, copy the server name,")
    print("  and put it in backend/.env as DB_SERVER=... (see README).")
    sys.exit(1)


def split_batches(sql_text):
    """Split a script on lines that contain only 'GO' (case-insensitive)."""
    batches, current = [], []
    for line in sql_text.splitlines():
        if re.fullmatch(r"\s*GO\s*(--.*)?", line, flags=re.IGNORECASE):
            if "".join(current).strip():
                batches.append("\n".join(current))
            current = []
        else:
            current.append(line)
    if "".join(current).strip():
        batches.append("\n".join(current))
    return batches


def reset(assume_yes):
    import db
    name = db.settings()["database"]
    if name != "LibraryManagement":
        print(f"schema.sql always creates 'LibraryManagement' but DB_NAME is '{name}'. Fix backend/.env.")
        sys.exit(1)
    if not assume_yes:
        answer = input(f"This will DROP and re-create the '{name}' database. Type YES to continue: ")
        if answer.strip() != "YES":
            print("Cancelled.")
            return
    batches = split_batches(SCHEMA.read_text(encoding="utf-8-sig"))
    print(f"Running {len(batches)} batches from database/schema.sql ...")
    with db.get_connection(database="master", timeout=15) as conn:
        cur = conn.cursor()
        for i, batch in enumerate(batches, 1):
            try:
                cur.execute(batch)
                while cur.nextset():      # make sure every statement in the batch runs
                    pass
            except pyodbc.Error as exc:
                first = batch.strip().splitlines()[0][:90]
                print(f"\n  Batch {i} failed: {first}\n  {db.clean_error(exc)}")
                sys.exit(1)
            print(f"\r  {i}/{len(batches)} batches done", end="", flush=True)
    print("\n  Database created.")
    check()


def check():
    import db
    info = db.health()
    print(f"\nConnected to {info['ServerName']} / {info['DatabaseName']}  "
          f"(SQL Server {info['Version']}, {info['Edition']}, driver: {info['Driver']}, auth: {info['Auth']})")
    counts = db.query_one("""
        SELECT (SELECT COUNT(*) FROM dbo.Members)          AS Members,
               (SELECT COUNT(*) FROM dbo.Categories)       AS Categories,
               (SELECT COUNT(*) FROM dbo.Books)            AS Books,
               (SELECT COUNT(*) FROM dbo.BookTransactions) AS Borrowings,
               (SELECT COUNT(*) FROM dbo.BookTransactions WHERE TransactionStatus = 'Issued') AS OnLoan
    """)
    for k, v in counts.items():
        print(f"  {k:<12} {v}")


def main():
    ap = argparse.ArgumentParser(description="LIBRORA database setup")
    ap.add_argument("--detect", action="store_true", help="find SQL Server and write backend/.env")
    ap.add_argument("--reset", action="store_true", help="drop + create LibraryManagement with sample data")
    ap.add_argument("--check", action="store_true", help="test connection and show row counts")
    ap.add_argument("--yes", action="store_true", help="do not ask for confirmation")
    a = ap.parse_args()
    if not (a.detect or a.reset or a.check):
        ap.print_help()
        return
    if a.detect:
        detect()
    try:
        if a.reset:
            reset(a.yes)
        elif a.check:
            check()
    except Exception as exc:  # DatabaseError has a friendly message
        print("\n  " + getattr(exc, "message", str(exc)))
        sys.exit(1)


if __name__ == "__main__":
    main()
