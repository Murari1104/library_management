"""
export_queries.py — writes database/analytics_queries.sql from the SQL Explorer
catalogue (queries/sql_explorer.py), so the queries shown in the app and the
ones you run in SSMS are always identical.

    python export_queries.py
"""

import textwrap
from pathlib import Path


HERE = Path(__file__).resolve().parent

# Load only the QUERIES list without connecting to a database
src = (HERE / "queries" / "sql_explorer.py").read_text(encoding="utf-8")
src = src.replace("from db import DatabaseError, query_one, query_with_columns", "")
ns = {}
exec(compile(src, "sql_explorer.py", "exec"), ns)
QUERIES = ns["QUERIES"]

out = [
    "/* =====================================================================",
    "   LIBRORA — Analytics query library",
    "   File   : database/analytics_queries.sql",
    "   Source : generated from backend/queries/sql_explorer.py",
    "            (run `python backend/export_queries.py` after editing it)",
    "",
    "   Open in SSMS, highlight one query and press F5 to run just that query.",
    "   Every query here is also shown and executed live on the",
    "   SQL Explorer page of the dashboard.",
    "   ===================================================================== */",
    "",
    "USE LibraryManagement;",
    "GO",
    "",
]
group = None
for i, q in enumerate(QUERIES, 1):
    if q["group"] != group:
        group = q["group"]
        out += ["", "/* " + "#" * 66, f"   {group.upper()}", "   " + "#" * 66 + " */", ""]
    label = f"{q['concept']}" if q["group"] != "Business questions" else f"Question {q['concept']}"
    out.append("-- " + "-" * 70)
    out.append(f"-- {i:02d}. {label} — {q['title']}")
    for line in textwrap.wrap("WHAT: " + q["what"], 70):
        out.append("--     " + line)
    for line in textwrap.wrap("WHY : " + q["why"], 70):
        out.append("--     " + line)
    out.append("-- " + "-" * 70)
    out.append(q["sql"].rstrip())
    out.append("GO")
    out.append("")

target = HERE.parent / "database" / "analytics_queries.sql"
target.write_text("\n".join(out), encoding="utf-8")
print(f"Wrote {len(QUERIES)} queries to {target}")
