# CLAUDE.md — instructions for Claude working on LIBRORA

You are helping **Murari** set up, run and present LIBRORA, a library reading-analytics
dashboard on **Microsoft SQL Server**. He knows Java and SQL, not Python or JavaScript:
explain in plain words, give exact clicks/commands, and do the work yourself where you can.

Read these first:
- `docs/PROJECT_GUIDE.md` — plain-language guide (setup, tables, queries, connection flow, viva Q&A)
- `README.md` — full technical reference (every file, API endpoint, query)

## What the project is (do not redesign it)

Database → Bridge → Screen:
1. **SQL Server** database `LibraryManagement`, built entirely by `database/schema.sql`
   (4 tables, 1 function, 4 views, 5 stored procedures, synthetic sample data with dates relative to today).
2. **Flask + pyodbc bridge** in `backend/` (`app.py` routes, `db.py` connection, `queries/*.py` all SQL).
3. **Dashboard** in `frontend/` (HTML/CSS/JS, Bootstrap 5, Chart.js; libraries vendored in `frontend/vendor/`).

The brief forbids: Spring Boot/Java backend, Firebase, Supabase, MySQL, SQLite, cloud DBs, hard-coded analytics.
This exact setup has been tested end to end on SQL Server 2022 Express + ODBC Driver 18 + Python 3.11.

## Target machine: office Lenovo ThinkPad (restricted)

- **No admin rights, USB blocked.** SSMS is (probably) installed.
- **SSMS is not SQL Server.** First check the engine exists:
  `sc query type= service state= all | findstr /i "MSSQL"` or `services.msc` → "SQL Server (…)".
  If no engine: it needs admin → tell Murari to ask IT for **SQL Server 2022 Express** (default settings,
  Windows Authentication). Do not try to bypass admin restrictions. (`install_sqlserver_express.bat` uses
  winget and also needs admin.)
- **Python packages are bundled** in `backend/wheels/` (Flask, pyodbc, python-dotenv, cp310–cp314 win_amd64);
  setup installs them with `--no-index` first, so PyPI access is not required.
- **ODBC:** `db.py` auto-picks ODBC Driver 18 → 17 → … → the built-in `SQL Server` driver that every Windows has.
- **Python without admin:** python.org installer, "Add python.exe to PATH", untick admin for py.exe, Install Now.
  Beware a `py` launcher that points to an uninstalled Python; `setup_unattended.bat` falls back to `python`.

## Setup procedure (run in this order)

1. Get the repo: `git clone https://github.com/Murari1104/library_management.git` (or GitHub "Download ZIP" if Git is unavailable; the folder is then `library_management-main`).
2. Verify the SQL Server engine is installed and running (see above).
3. Run `setup_unattended.bat` from the repo root. It writes everything to `setup_log.txt`:
   finds a working Python 3.9+, creates `backend\.venv`, installs bundled wheels, runs
   `backend\init_db.py --detect` (reads SQL instance names from the registry, tries `localhost`,
   `localhost\SQLEXPRESS`, `(localdb)\MSSQLLocalDB`…, writes `backend\.env`), then `init_db.py --reset --yes`
   (drops + recreates LibraryManagement). Expected tail of the log:
   `Members 164 · Categories 10 · Books 80 · Borrowings ~1850 · OnLoan ~65 · SETUP OK`.
   (`setup.bat` is the interactive version; it asks the user to type YES.)
4. Run `run.bat` → Flask on http://localhost:5000 (keep the window open).
5. Verify: `GET /api/health` returns the server name; every page loads; sidebar says "SQL Server connected".
6. SSMS: Server `localhost\SQLEXPRESS` (or the `DB_SERVER` value in `backend\.env`), Windows Authentication,
   tick **Trust Server Certificate**. Open `database\presentation_demo.sql` and run it (F5) to confirm.

If something fails, read `setup_log.txt`, then see "If something goes wrong" in `docs/PROJECT_GUIDE.md`.

## Rules for you

- **Never run `database/schema.sql` or `init_db.py --reset` against a database with real data** without asking:
  it DROPS `LibraryManagement`. On a fresh demo install it is expected.
- Never commit `backend/.env` or `backend/.venv` (already in `.gitignore`).
- Never ask Murari to paste passwords or tokens into chat; Windows Authentication needs none.
- Keep SQL in `backend/queries/*.py` (parameterised with `?`); if you edit `queries/sql_explorer.py`,
  run `python backend/export_queries.py` to regenerate `database/analytics_queries.sql`.
- Presentation flow (SSMS first, then dashboard, then live insert visible in SSMS) is in
  `docs/PROJECT_GUIDE.md` section 3 and `database/presentation_demo.sql`.
