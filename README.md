# 📚 LIBRORA — Library User Behaviour & Reading Intelligence Dashboard

> A library management and **reading-analytics** application built on **Microsoft SQL Server**.
> It records who borrows what, and turns those borrowing records into insight about
> **what different age groups like to read**, all calculated live with T-SQL.

![Overview](docs/screenshots/overview.jpg)

> **New here? Start with [`docs/PROJECT_GUIDE.md`](docs/PROJECT_GUIDE.md)**: a plain-language walkthrough of setup,
> the 4 tables, where to run each query, how the dashboard connects to SQL Server, and viva questions with answers.

---

## Contents

1. [What the project does](#1-what-the-project-does)
2. [Technology stack and architecture](#2-technology-stack-and-architecture)
3. [Project structure: every file explained](#3-project-structure-every-file-explained)
4. [Prerequisites](#4-prerequisites)
5. [Quick start on Windows (about 5 minutes)](#5-quick-start-on-windows-about-5-minutes)
6. [Manual setup, step by step](#6-manual-setup-step-by-step)
7. [Configuring the SQL Server connection (`.env`)](#7-configuring-the-sql-server-connection-env)
8. [Pushing the project to GitHub](#8-pushing-the-project-to-github)
9. [Installing and running on another computer](#9-installing-and-running-on-another-computer)
10. [Database design](#10-database-design)
11. [How each analytic is calculated](#11-how-each-analytic-is-calculated)
12. [The SQL Explorer page](#12-the-sql-explorer-page)
13. [REST API reference](#13-rest-api-reference)
14. [Frontend: how the dashboard works](#14-frontend-how-the-dashboard-works)
15. [Data privacy](#15-data-privacy)
16. [Testing checklist](#16-testing-checklist)
17. [Troubleshooting](#17-troubleshooting)
18. [Presenting the project (demo script)](#18-presenting-the-project-demo-script)
19. [FAQ](#19-faq)

---

## 1. What the project does

Most library systems only track books. LIBRORA's **main goal is reader behaviour**:
it stores member information, records every borrowing, and analyses the borrowing
history to answer questions like:

| Question | Where you see the answer |
|---|---|
| Which age group borrows the most books? | Overview → insight card 1 · SQL Explorer → Question C |
| Which category is most popular among readers aged 18–25? | Overview → insight card 2 · Question B |
| Do younger readers prefer educational or technology books? | Overview → insight card 3 · heatmap rows *Under 13* and *13–17* |
| Which categories are popular among adult readers? | Overview → insight card 4 · Reading Analytics → section A |
| What are the most borrowed genres overall? | Reading Analytics → section B |
| Which members borrow books frequently? | Overview → *Most active readers* · Question E |
| How have reading preferences changed month by month? | Reading Analytics → section F |
| Which books are most popular within each age group? | Reading Analytics → section D |

**Every number is calculated from the `BookTransactions` table in SQL Server.** Nothing
is hard-coded. Issue a book and the dashboard changes immediately.

### Features

- **Overview**: 6 KPI cards, 4 "question → answer" insight cards, monthly trend, top categories, age-group chart, top books, most active readers.
- **Reading Analytics**: sections A–F from the brief, an interactive **age group × category heatmap** (click a cell to see the books behind it), date and category filters, quick ranges, **CSV export** for every section.
- **Members**: searchable directory with age, favourite category, books on loan, overdue flags; a **profile drawer** with category preferences and full borrowing history; add, edit and delete members.
- **Book Inventory**: live availability (copies on the shelf), popularity, *never borrowed* filter; add, edit and delete books.
- **Categories**: cards with titles, copies, borrowings, readers and loans; add, edit and delete categories.
- **Issue & Return**: issue form with live rule checks and a list of open loans (overdue first) with one-click return.
- **Transaction History**: the full borrowing log with filters, server-side paging and CSV export.
- **SQL Explorer**: 23 real T-SQL queries (13 SQL concepts plus business questions A–J), each with the SQL code, an explanation of what it does and why it is used, a **live result from SQL Server**, and a copy button. A read-only query console lets you run your own `SELECT` queries.

| Reading analytics | Heatmap drill-down |
|---|---|
| ![Analytics](docs/screenshots/analytics.jpg) | ![Heatmap](docs/screenshots/heatmap_click.jpg) |

| Member profile | Issue & return |
|---|---|
| ![Profile](docs/screenshots/profile.jpg) | ![Circulation](docs/screenshots/circulation.jpg) |

---

## 2. Technology stack and architecture

| Layer | Technology | Why |
|---|---|---|
| Database | **Microsoft SQL Server** (Express, Developer or Standard), **T-SQL**, SSMS | All data and all analytics logic: tables, views, functions, stored procedures |
| Bridge | **Python 3 + Flask** + **pyodbc** | A browser cannot talk to SQL Server directly. Flask receives a request, runs the SQL through pyodbc, and returns JSON |
| Frontend | **HTML5, CSS3, JavaScript, Bootstrap 5, Chart.js** | The dashboard UI, served locally and opened in Chrome |

No Java, Spring Boot, Firebase, Supabase, MySQL, SQLite or cloud database is used.
Bootstrap, Chart.js, the icons and the Inter font are stored in `frontend/vendor/`,
so **the app works fully offline**.

```mermaid
flowchart LR
    A[Chrome<br/>localhost:5000] -- "fetch /api/..." --> B[Flask app.py]
    B -- "JSON" --> A
    B --> C[queries/*.py<br/>parameterised T-SQL]
    C -- pyodbc + ODBC Driver --> D[(SQL Server<br/>LibraryManagement)]
    D --> E[Views<br/>vw_BorrowingDetails ...]
    D --> F[Stored procedures<br/>usp_IssueBook ...]
```

**One request, start to finish (example: the "Popular categories" table):**

1. `frontend/js/pages/analytics.js` calls `API.get("/api/analytics/categories", {from, to, category})`.
2. `backend/app.py` route `/api/analytics/categories` calls `analytics.popular_categories(filters)`.
3. `backend/queries/analytics.py` builds a **parameterised** query on `dbo.vw_BorrowingDetails` (`?` placeholders, so it is safe from SQL injection) and calls `db.query()`.
4. `backend/db.py` opens a pyodbc connection, executes the SQL, and converts the rows into dictionaries.
5. Flask returns JSON. The page draws the table.

---

## 3. Project structure: every file explained

```
librora/
├── README.md                      ← this file
├── CLAUDE.md                      ← setup instructions Claude reads automatically
├── docs/PROJECT_GUIDE.md          ← plain-language guide + viva Q&A
├── .gitignore                     ← keeps .venv and your .env password out of GitHub
├── setup.bat                      ← Windows one-time setup (venv, packages, DB)
├── setup_unattended.bat           ← same, no questions, writes setup_log.txt
├── install_sqlserver_express.bat  ← installs free SQL Server 2022 Express via winget
├── run.bat                        ← Windows: start the app
├── setup.sh / run.sh              ← the same for macOS / Linux
│
├── database/
│   ├── schema.sql                 ← ★ COMPLETE database: tables, constraints, indexes,
│   │                                  function, views, stored procedures, sample data
│   ├── analytics_queries.sql      ← all 23 analytics queries, ready to run in SSMS
│   ├── presentation_demo.sql      ← 7-step SSMS demo script for presentations
│   └── tools/
│       └── generate_sample_data.py← (optional) regenerates the synthetic sample data
│
├── backend/
│   ├── wheels/                    ← bundled Python packages for offline install
│   ├── app.py                     ← Flask web server: serves the UI and the /api routes
│   ├── db.py                      ← the ONLY file that connects to SQL Server (pyodbc)
│   ├── init_db.py                 ← finds your SQL Server, creates the DB, tests connection
│   ├── export_queries.py          ← writes database/analytics_queries.sql from the catalogue
│   ├── requirements.txt           ← Python packages: Flask, pyodbc, python-dotenv
│   ├── .env.example               ← connection settings template (copy to .env)
│   └── queries/                   ← all SQL used by the app, one module per area
│       ├── analytics.py           ← Overview + Reading Analytics (sections A–F, insights)
│       ├── members.py             ← member directory, profile, add/edit/delete
│       ├── books.py               ← inventory, add/edit/delete
│       ├── categories.py          ← categories with stats, add/edit/delete
│       ├── transactions.py        ← issue / return (stored procedures), history, paging
│       └── sql_explorer.py        ← the 23 showcase queries + read-only console
│
├── frontend/
│   ├── index.html                 ← page shell: sidebar, top bar, modals
│   ├── css/styles.css             ← the design system (colours, cards, tables, heatmap)
│   ├── js/
│   │   ├── api.js                 ← fetch() wrapper for all /api calls
│   │   ├── ui.js                  ← formatting, toasts, form modal, confirm dialog
│   │   ├── charts.js              ← Chart.js defaults + colour rules
│   │   ├── app.js                 ← router (#/page), connection status, start-up
│   │   └── pages/                 ← one file per sidebar page
│   │       ├── overview.js  analytics.js  members.js  books.js
│   │       └── categories.js  circulation.js  transactions.js  sql.js
│   └── vendor/                    ← Bootstrap 5, Chart.js 4, Bootstrap Icons, Inter font (offline)
│
└── docs/screenshots/              ← images used in this README
```

---

## 4. Prerequisites

| Software | Version | Notes |
|---|---|---|
| **Microsoft SQL Server (Database Engine)** | 2016 or newer | Express (free) or Developer (free) edition is fine |
| **SQL Server Management Studio (SSMS)** | any recent | Optional, but useful for viewing the database |

> ⚠️ **SSMS is not SQL Server.** SSMS is only the *management tool*. If you installed SSMS but never
> installed the SQL Server **engine**, there is nothing to connect to. Check: `services.msc` should list
> **SQL Server (SQLEXPRESS)** or **SQL Server (MSSQLSERVER)**. If it doesn't, double-click
> **`install_sqlserver_express.bat`** (installs free SQL Server 2022 Express with `winget`; click **Yes** on the
> Windows admin prompt; ~10 minutes), or download *SQL Server 2022 Express* from Microsoft and choose **Basic**.
| **Python** | 3.10 or newer | During installation tick **"Add python.exe to PATH"** |
| **ODBC Driver 18 (or 17) for SQL Server** | | Usually installed with SQL Server or SSMS. If not, see [below](#install-the-odbc-driver) |
| **Google Chrome** | any | Edge and Firefox also work |
| **Git** | any | Only needed for GitHub |

Check what you have by opening **Command Prompt** and typing:

```bat
python --version
sqlcmd -?            :: optional, comes with SQL Server tools
```

#### Restricted / office laptops (no admin, no USB)

- **Python packages are bundled** in `backend/wheels/` (Flask, pyodbc, python-dotenv for Python 3.10–3.14, 64-bit Windows),
  so `setup.bat` installs them **offline**: no access to pypi.org needed.
- **No ODBC install needed:** if *ODBC Driver 17/18* is missing, the app automatically uses the basic
  **"SQL Server"** driver that ships with every Windows.
- **Python without admin:** python.org installer → tick *Add python.exe to PATH*, untick *Use admin privileges* → *Install Now* (per-user).
- **No Git needed:** on GitHub use **Code → Download ZIP**, extract, run `setup.bat`.
- **The SQL Server engine does need admin.** Check `services.msc` for *SQL Server (…)*; if it's missing, ask IT to
  install SQL Server 2022 Express. SSMS alone is not enough.

#### Install the ODBC driver

If setup says *"No SQL Server ODBC driver found"*:
download **"ODBC Driver 18 for SQL Server"** (x64) from Microsoft's
*Download ODBC Driver for SQL Server* page, install it, and run setup again.

---

## 5. Quick start on Windows (about 5 minutes)

1. Make sure the **SQL Server service is running** (it starts automatically after installation).
2. Double-click **`setup.bat`** in the project folder. It will:
   - create a Python virtual environment in `backend\.venv`
   - install Flask, pyodbc and python-dotenv
   - **find your SQL Server automatically** (it tries `localhost`, `localhost\SQLEXPRESS`, `(localdb)\MSSQLLocalDB` and more) and save it in `backend\.env`
   - ask you to type `YES`, then **create the `LibraryManagement` database** with sample data
3. Double-click **`run.bat`**. Chrome opens **http://localhost:5000**.

> Prefer no prompts? `setup_unattended.bat` does the same steps without asking and writes everything to
> `setup_log.txt`. It also searches for a working Python and reads your SQL Server instance names from the registry.

That's it. The sidebar shows **● SQL Server connected** with your server name.

> Stop the app with **Ctrl + C** in the black window (or just close it).

---

## 6. Manual setup, step by step

Use this if you prefer to see each step, or if `setup.bat` stopped with an error.

### Step 1: Create the database

**Option A: with SSMS (recommended for learning)**

1. Open SSMS → **Connect** to your server (e.g. `localhost` or `localhost\SQLEXPRESS`, *Windows Authentication*).
2. **File → Open → File…** → choose `database\schema.sql`.
3. Press **F5** (Execute). After a few seconds the message *"LibraryManagement database created successfully."* appears.
4. In Object Explorer, right-click **Databases → Refresh**. You will see **LibraryManagement** with 4 tables, 4 views, 1 function and 5 stored procedures.

**Option B: with the Python script (no SSMS needed)**: see Step 3.

### Step 2: Create the Python environment

Open **Command Prompt** in the project folder:

```bat
cd backend
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
```

`(.venv)` now appears at the start of the prompt. That means the virtual environment is active.
A virtual environment is a private folder of Python packages just for this project,
similar to how Maven keeps dependencies per project in Java.

### Step 3: Configure and test the connection

```bat
copy .env.example .env
python init_db.py --detect          :: finds SQL Server, writes DB_SERVER into .env
python init_db.py --reset           :: (only if you skipped Step 1) creates the database
python init_db.py --check           :: prints server, version and row counts
```

Expected output of `--check`:

```
Connected to MSI\SQLEXPRESS / LibraryManagement  (SQL Server 16.0..., Express Edition, driver: ODBC Driver 18 for SQL Server, auth: Windows)
  Members      164
  Categories   10
  Books        80
  Borrowings   ~1850
  OnLoan       ~65
```

### Step 4: Run

```bat
python app.py
```

Open **http://localhost:5000** in Chrome (it opens automatically).

---

## 7. Configuring the SQL Server connection (`.env`)

`backend/.env` holds your local settings. It is **never** uploaded to GitHub.

```ini
DB_SERVER=localhost\SQLEXPRESS     # exactly what you type in the SSMS "Server name" box
DB_NAME=LibraryManagement
DB_DRIVER=                         # empty = pick the newest installed driver automatically
DB_TRUSTED_CONNECTION=yes          # yes = Windows Authentication (no password)
DB_USER=
DB_PASSWORD=
APP_PORT=5000
OPEN_BROWSER=yes
```

### Finding your server name

- Open SSMS: the **Server name** in the *Connect* dialog is the value you need.
- Or run `services.msc` and look for **SQL Server (MSSQLSERVER)**, which means use `localhost`,
  or **SQL Server (SQLEXPRESS)**, which means use `localhost\SQLEXPRESS`.

### Using a SQL Server login instead of Windows Authentication

1. In SSMS: right-click the server → **Properties → Security** → choose **SQL Server and Windows Authentication mode** → restart the SQL Server service.
2. **Security → Logins → New Login…** → e.g. `librora_app`, *SQL Server authentication*, set a password. Under **User Mapping** tick `LibraryManagement` and role `db_owner`.
3. In `.env`:
   ```ini
   DB_TRUSTED_CONNECTION=no
   DB_USER=librora_app
   DB_PASSWORD=YourStrongPassword!
   ```

---

## 8. Pushing the project to GitHub

`.gitignore` already excludes `backend/.venv/` (large, machine-specific) and
`backend/.env` (your settings and password). **Check this before every push.**

### First time

1. Create an empty repository on GitHub (e.g. `librora`), **without** a README (you already have one).
2. In the project folder:

```bat
git init
git add .
git status                                  :: make sure .env and .venv are NOT listed
git commit -m "LIBRORA: SQL Server reading analytics dashboard"
git branch -M main
git remote add origin https://github.com/Murari1104/library_management.git
git push -u origin main
```

If you use the GitHub CLI, steps 1–2 become: `gh repo create librora --public --source . --push`.

### Later changes

```bat
git add .
git commit -m "Describe what you changed"
git push
```

> The sample data is **synthetic** (fake people, `example.com` emails, invalid `+91 00000` phone numbers), so it is safe to publish.

---

## 9. Installing and running on another computer

### A. The other computer has its own SQL Server (most common)

```bat
:: 1. Install: SQL Server (Express), Python 3.10+ (tick "Add to PATH"), ODBC Driver 18, Git
:: 2. Get the code
git clone https://github.com/Murari1104/library_management.git
cd librora
:: 3. Set up and run
setup.bat
run.bat
```

`setup.bat` detects that computer's SQL Server, writes its own `backend\.env`, and builds the
database with the same sample data. All sample dates are **relative to the day you install**
(for example *"issued 12 days ago"*), so the dashboard always shows the most recent 24 months.

**macOS / Linux:** SQL Server runs through Docker:

```bash
docker run -e "ACCEPT_EULA=Y" -e "MSSQL_SA_PASSWORD=Strong!Passw0rd" -p 1433:1433 -d mcr.microsoft.com/mssql/server:2022-latest
# install the Microsoft ODBC Driver 18 for your OS (Microsoft docs: "Install the Microsoft ODBC driver for SQL Server (macOS/Linux)")
cp backend/.env.example backend/.env    # set DB_SERVER=localhost, DB_TRUSTED_CONNECTION=no, DB_USER=sa, DB_PASSWORD=Strong!Passw0rd
./setup.sh
./run.sh
```

### B. Several computers sharing ONE SQL Server over the network

On the **server PC** (the one with SQL Server):

1. **SQL Server Configuration Manager → SQL Server Network Configuration → Protocols for SQLEXPRESS → TCP/IP → Enable.**
   In TCP/IP properties → *IP Addresses* → *IPAll* → set **TCP Port = 1433** (clear *TCP Dynamic Ports*). Restart the SQL Server service.
2. Allow port **1433** through Windows Firewall (Inbound rule → Port → TCP 1433).
3. Create a SQL Server login (see [section 7](#using-a-sql-server-login-instead-of-windows-authentication)).
4. Find the PC's IP address with `ipconfig` (e.g. `192.168.1.20`).

On each **client PC**, set `backend\.env`:

```ini
DB_SERVER=192.168.1.20,1433
DB_TRUSTED_CONNECTION=no
DB_USER=librora_app
DB_PASSWORD=YourStrongPassword!
```

Then run `run.bat` (skip `--reset` on clients, because the database already exists on the server).

---

## 10. Database design

### Entity-relationship diagram

```mermaid
erDiagram
    Members ||--o{ BookTransactions : borrows
    Books   ||--o{ BookTransactions : "is borrowed in"
    Categories ||--o{ Books : contains

    Members {
        int MemberID PK "IDENTITY"
        nvarchar FullName
        nvarchar Email UK
        date DateOfBirth "age is CALCULATED"
        varchar Phone
        date JoinedDate
        varchar MemberStatus "Active | Inactive | Suspended"
    }
    Categories {
        int CategoryID PK
        nvarchar CategoryName UK
        nvarchar Description
    }
    Books {
        int BookID PK
        nvarchar Title
        nvarchar Author
        varchar ISBN UK
        int CategoryID FK
        nvarchar Publisher
        smallint PublishedYear
        int TotalCopies
    }
    BookTransactions {
        int TransactionID PK
        int BookID FK
        int MemberID FK
        date IssueDate
        date DueDate
        date ReturnDate "NULL while on loan"
        varchar TransactionStatus "Issued | Returned"
    }
```

### Tables

| Table | Purpose | Key constraints |
|---|---|---|
| `Members` | Registered readers | `UNIQUE(Email)`, `CHECK` status list, `CHECK` email shape, `CHECK DateOfBirth <= JoinedDate` |
| `Categories` | Genres | `UNIQUE(CategoryName)` |
| `Books` | One row per **title**; `TotalCopies` = physical copies | `UNIQUE(ISBN)`, `FK → Categories`, `CHECK` copies 0–500, `CHECK` year |
| `BookTransactions` | **Every borrowing ever**. Returned rows are kept forever as analytics history | `FK → Books`, `FK → Members`, `CHECK DueDate >= IssueDate`, `CHECK ReturnDate >= IssueDate`, `CHECK` status ↔ return date agree |

**Design decisions worth explaining:**

- **Age is never stored.** `dbo.fn_AgeGroup(@DateOfBirth, @AsOfDate)` calculates it, so it is correct on any day.
  `DATEDIFF(YEAR, …)` only counts year boundaries, so the function subtracts 1 if the birthday hasn't happened yet that year.
- **Age group in analytics = age at the time of borrowing.** A book borrowed by a 17-year-old stays a *13–17* borrowing
  even after that member turns 18. This keeps historical trends honest. (The Members page shows *current* age.)
- **"Overdue" is not stored.** It is derived: `Issued AND DueDate < today` in `vw_BorrowingDetails`. A stored status would go stale overnight.
- **Available copies are not stored.** Available = `TotalCopies − currently issued`, calculated in `vw_BookInventory`, so it can never drift out of sync.
- **Books and members with history can't be deleted.** The foreign keys protect the analytics history. Members are set to *Inactive*; books to 0 copies.

### Indexes

| Index | Used by |
|---|---|
| `IX_Books_CategoryID` | category joins and filters |
| `IX_Tx_MemberID`, `IX_Tx_BookID` | member profiles, book popularity |
| `IX_Tx_IssueDate` | date-range filters, monthly trends |
| `IX_Tx_OpenLoans` (**filtered**: `WHERE TransactionStatus = 'Issued'`) | "currently issued", overdue checks, issue rules |
| `IX_Members_FullName`, `IX_Members_Status`, `IX_Books_Title` | search boxes and status filters |

### Function, views and stored procedures

| Object | What it is |
|---|---|
| `dbo.fn_AgeGroup` | Inline table-valued function: age, age-group label, sort order. Used with `CROSS APPLY` |
| `dbo.vw_MemberProfile` | Members + current age + age group |
| `dbo.vw_BorrowingDetails` | **The analytics base view**: every loan + book + category + member + age group at borrowing + effective status + days overdue. No email/phone/DOB columns |
| `dbo.vw_BookInventory` | Books with copies issued/available, times borrowed, unique readers (`LEFT JOIN`, so never-borrowed books show 0) |
| `dbo.vw_MemberReadingSummary` | Per member: totals, on loan, overdue, **favourite category** (`ROW_NUMBER()`) |
| `dbo.usp_IssueBook` | Issues a book. Enforces: member exists and is active, no overdue books, fewer than 5 loans, not already holding this title, a copy is available. Uses a transaction with `UPDLOCK` so two people can't take the last copy at once |
| `dbo.usp_ReturnBook` | Returns a loan and reports days late |
| `dbo.usp_GetMemberProfile` | Returns 3 result sets: summary, category preferences, history |
| `dbo.usp_ReadingPreferencesByAgeGroup` | Top category per age group (`RANK()`), with optional `@FromDate`, `@ToDate`, `@CategoryID` |
| `dbo.usp_DashboardSummary` | All KPI numbers in one call |

### Sample data (synthetic, clearly labelled)

| | Count | Notes |
|---|---|---|
| Members | 164 | Fictional names, `@example.com` emails, `+91 00000 …` phones; ages 8–74 across all six age groups; ~10% inactive, a few suspended; 9 have **never borrowed** (for Question H) |
| Categories | 10 | Education, Technology, Science, Philosophy, Fiction, History, Business, Psychology, Self Development, Literature |
| Books | 80 | Real, well-known titles; **ISBNs are synthetic** (`979-8-…`); 4 are **never borrowed** (for Question I) |
| Borrowings | ~1,850 | 24 months of history with growth and seasonality; ~65 on loan, ~20 overdue |

Each age group has different tastes built in (for example, 18–25 lean towards Technology and 51+ towards History, Literature and Philosophy), so the analytics have real patterns to discover.
To change the data, edit `database/tools/generate_sample_data.py` and run it. It rewrites the sample-data block inside `schema.sql`.

---

## 11. How each analytic is calculated

| Dashboard section | API endpoint | SQL (in `backend/queries/analytics.py`) |
|---|---|---|
| KPI cards | `/api/dashboard/summary` | `EXEC dbo.usp_DashboardSummary` |
| Insight cards | `/api/analytics/insights` | Combines the age-group, heatmap and category results below + `HAVING COUNT(*) > 5` |
| **A.** Preferences by age group | `/api/analytics/age-groups` | `GROUP BY AgeGroup` + `usp_ReadingPreferencesByAgeGroup` (`RANK`) + `ROW_NUMBER` for 2nd/3rd place |
| **B.** Popular categories | `/api/analytics/categories` | `Categories LEFT JOIN` filtered loans; `COUNT`, `COUNT(DISTINCT MemberID)`, `SUM(COUNT(*)) OVER ()` for the % |
| **C.** Age group × category | `/api/analytics/heatmap` | `GROUP BY AgeGroup, CategoryName`, then pivoted into a 6 × 10 matrix (zeros filled) |
| **D.** Most popular books | `/api/analytics/top-books`, `/top-books-by-age` | `TOP (n)` … `GROUP BY BookID`; per age group with `ROW_NUMBER() OVER (PARTITION BY AgeGroup …)` |
| **E.** Demographics | `/api/analytics/demographics` | `vw_MemberProfile GROUP BY AgeGroup`; new members `GROUP BY DATEFROMPARTS(YEAR, MONTH, 1)`; status counts |
| **F.** Monthly trends | `/api/analytics/monthly-trends` | `GROUP BY IssueMonth, CategoryName` |

**Filters**: the date range and category filters are added as `WHERE IssueDate >= ? AND IssueDate <= ? AND CategoryID = ?`, always with parameters, never string concatenation.
**Returned books are always included**, because every query reads `vw_BorrowingDetails`, which contains both `Issued` and `Returned` rows.

---

## 12. The SQL Explorer page

Each entry shows **SQL code, What it does, Why it is used, the Actual result from SQL Server** (run live) and a **Copy query** button. For views and procedures it also shows the **definition stored in SQL Server** (read with `OBJECT_DEFINITION`).

| # | SQL concept | Example |
|---|---|---|
| 1 | SELECT & WHERE | Active members who joined in the last 6 months |
| 2 | ORDER BY | Newest books first, then alphabetical |
| 3 | GROUP BY & HAVING | Titles and copies per category |
| 4 | COUNT & SUM | Library-wide totals with conditional aggregation |
| 5 | INNER JOIN | Latest borrowings with book, category, member |
| 6 | LEFT JOIN | Least borrowed books, including never borrowed |
| 7 | DATEDIFF | Average days kept and late returns per category |
| 8 | CASE | Members per age group, age calculated from DOB |
| 9 | Subquery | Members who borrow more than the average member |
| 10 | CTE | Month-over-month change (`WITH … LAG`) |
| 11 | Window functions | Top 3 books per category with `ROW_NUMBER`, `RANK`, `DENSE_RANK` |
| 12 | Views | `vw_MemberReadingSummary` |
| 13 | Stored procedures | `usp_ReadingPreferencesByAgeGroup` |

| Question | Query |
|---|---|
| A | Most popular category by age group (correlated subquery) |
| B | Most borrowed genres among readers aged 18–25 |
| C | Age group with the highest number of borrowings (+ per reader) |
| D | Top 5 most borrowed books (`TOP … WITH TIES`) |
| E | Members who borrowed more than five books |
| F | Categories with the most unique readers |
| G | Monthly borrowing trends (last 12 months) |
| H | Members who have never borrowed a book (`LEFT JOIN … IS NULL`) |
| I | Books that have never been borrowed (`NOT EXISTS`) |
| J | Most popular category per age group with `ROW_NUMBER` and `RANK` |

The same 23 queries are in **`database/analytics_queries.sql`**, so you can run them in SSMS (highlight one query → F5).
If you edit `backend/queries/sql_explorer.py`, run `python export_queries.py` to refresh that file.

**Query console:** type any `SELECT`/`WITH` query. For safety it runs inside a transaction that is always **rolled back**, allows one statement only, blocks data-changing keywords (`INSERT`, `UPDATE`, `DELETE`, `DROP`, `EXEC` …), and returns at most 500 rows with a 15-second timeout.

---

## 13. REST API reference

All endpoints return JSON. Analytics endpoints accept `?from=YYYY-MM-DD&to=YYYY-MM-DD&category=<id>`.

| Method | Path | Description |
|---|---|---|
| GET | `/api/health` | Server name, version, driver, auth mode |
| GET | `/api/dashboard/summary` | KPI numbers |
| GET | `/api/analytics/insights` | Answers to the key questions |
| GET | `/api/analytics/age-groups` | Section A |
| GET | `/api/analytics/categories` | Section B |
| GET | `/api/analytics/heatmap` | Section C matrix |
| GET | `/api/analytics/top-books?limit=10&ageGroup=18-25` | Section D |
| GET | `/api/analytics/top-books-by-age?perGroup=3` | Top books within each age group |
| GET | `/api/analytics/demographics` | Section E |
| GET | `/api/analytics/monthly-trends` | Section F |
| GET | `/api/analytics/frequent-borrowers?limit=10` | Most active readers (names only) |
| GET | `/api/export/<name>.csv` | CSV: `age-groups`, `categories`, `heatmap`, `top-books`, `top-books-by-age`, `monthly-trends`, `frequent-borrowers`, `transactions` |
| GET/POST | `/api/members` | List (`?search=&status=&ageGroup=`) / create |
| GET/PUT/DELETE | `/api/members/<id>` | Profile (3 result sets) / update / delete |
| GET | `/api/members/lookup` | Active members for the issue form |
| GET/POST | `/api/books` | List (`?search=&category=&availability=available\|out\|never`) / create |
| PUT/DELETE | `/api/books/<id>` | Update / delete |
| GET | `/api/books/lookup` | Books with a copy available |
| GET/POST | `/api/categories` | List with statistics / create |
| PUT/DELETE | `/api/categories/<id>` | Update / delete |
| GET | `/api/transactions` | History (`?status=Issued\|Overdue\|Returned\|Open&search=&from=&to=&category=&page=&pageSize=`) |
| POST | `/api/transactions/issue` | `{"MemberID":1,"BookID":2,"LoanDays":14}` → `usp_IssueBook` |
| POST | `/api/transactions/<id>/return` | → `usp_ReturnBook` |
| GET | `/api/sql/queries` | SQL Explorer catalogue |
| GET | `/api/sql/queries/<id>/run` | Run one catalogue query |
| POST | `/api/sql/console` | `{"sql":"SELECT …"}`, read-only |

Errors come back as `{"error": "message"}` with a proper HTTP status (400 validation, 404 not found, 409 conflict, 503 database unreachable).

---

## 14. Frontend: how the dashboard works

- **Single page app with a hash router.** `#/overview`, `#/analytics`, `#/members`… `app.js` reads the hash and calls `Pages.<name>.render()`.
- **One file per page** in `js/pages/`. Each page builds its HTML, calls the API, and draws charts.
- **Shared helpers**: `api.js` (fetch + error handling), `ui.js` (number/date formatting, toasts, the reusable form modal, confirm dialog), `charts.js` (Chart.js theme).
- **Colour rules** (`charts.js`): age groups always keep the same colour on every chart; each category gets a fixed colour from its overall popularity, so filtering never repaints it (the 3 smallest categories share grey "Other"); the heatmap uses one blue scale (light = few, dark = many). Status colours (green/amber/red) are only used for status and always come with an icon and label.
- **Dynamic updates**: after issuing or returning a book, the open-loans list, the overdue badge and lookups reload; every page reads fresh data from SQL Server when opened, and **Refresh** reloads the current page.
- **Responsive**: the sidebar collapses into a menu button on narrow screens.

---

## 15. Data privacy

- Email and date of birth are used **only** for library administration (member directory and profile) and **age-group analysis**.
- Analytics views and endpoints **never return email, phone or date of birth**. `vw_BorrowingDetails` doesn't even contain those columns. CSV exports of analytics contain names at most.
- Reports use **age groups**, not individual profiling.
- The app does **not** connect to or read any email inbox.
- All development data is **synthetic**. `backend/.env` (credentials) is git-ignored.

---

## 16. Testing checklist

Run through this after setup (and before a presentation):

| # | Test | Expected |
|---|---|---|
| 1 | `python init_db.py --check` | Server name + counts (164 / 10 / 80 / ~1850) |
| 2 | Open http://localhost:5000 | Sidebar: **● SQL Server connected** |
| 3 | Overview | 6 KPIs, 4 insight cards, charts and tables filled |
| 4 | Reading Analytics → *6M* | All sections change; heatmap totals drop |
| 5 | Click a heatmap cell | Cell details list the books |
| 6 | Export CSV → *Popular categories* | `librora-categories.csv` downloads and opens in Excel |
| 7 | Members → search "sharma" → click a member | Profile drawer with chart and history |
| 8 | Add a member (DOB 2005-06-01) | Appears with age group 18–25 |
| 9 | Issue & Return → issue a book to that member | Toast with due date; *On loan now* +1; book's available copies −1 |
| 10 | Issue the same book again to the same member | Error: *Member already has a copy of this book.* (from `usp_IssueBook`) |
| 11 | Issue a book to a member with overdue loans | Error: *Member has overdue books…* |
| 12 | Return the loan | Toast *Returned on time*; analytics still count it (history kept) |
| 13 | Book Inventory → delete a borrowed book | Refused with explanation (history protected) |
| 14 | SQL Explorer → each query | Live result table; *Copy query* works |
| 15 | Console: `DELETE FROM Members` | Refused: read-only console |
| 16 | Stop the SQL Server service, reload | Friendly "Can't reach SQL Server" panel with fix steps |

---

## 17. Troubleshooting

| Problem | Fix |
|---|---|
| `'python' is not recognized` | Reinstall Python and tick **Add python.exe to PATH**, or use `py` instead of `python` |
| `Unable to create process using '...Python315\python.exe'` | The `py` launcher points at a Python version you uninstalled. `setup_unattended.bat` automatically falls back to a working `python`; or uninstall the broken entry in *Apps & features* |
| Setup says *Could not find SQL Server automatically* and lists no instances | Only SSMS is installed, not the engine. Run `install_sqlserver_express.bat` (see [Prerequisites](#4-prerequisites)) |
| `No SQL Server ODBC driver found` / `IM002` | Install **ODBC Driver 18 for SQL Server** (x64) |
| `Cannot connect to SQL Server` / `08001` / *server was not found* | Check `services.msc` → **SQL Server (…)** is *Running*. Check `DB_SERVER` in `backend/.env` matches SSMS exactly (e.g. `localhost\SQLEXPRESS`) |
| `Login failed for user` (`28000`) | Windows auth: you're logged into Windows as a different user than the SQL admin. Use a SQL login ([section 7](#using-a-sql-server-login-instead-of-windows-authentication)) |
| `SSL Provider: certificate chain … not trusted` | Already handled with `TrustServerCertificate=yes`. If you set `DB_DRIVER` manually, keep driver 17/18 |
| `Cannot drop database … currently in use` | Close SSMS query windows using the database and stop `app.py`, then reset again |
| Port 5000 already in use | Set `APP_PORT=5050` in `backend/.env` |
| Page loads but charts are empty | Open Chrome DevTools (F12) → Console; check the black server window for errors |
| `setup.bat` closes instantly | Run it from Command Prompt to read the error: `cd path\to\librora` then `setup.bat` |
| `(localdb)` server | LocalDB works too: `DB_SERVER=(localdb)\MSSQLLocalDB` |

---

## 18. Presenting the project (demo script)

1. **Problem (30 s):** libraries track books, not readers. LIBRORA analyses *who* reads *what*.
2. **Database (2 min):** open SSMS → show the 4 tables and FKs → explain *age is calculated*, *overdue is derived*, *history is never deleted* → run `SELECT * FROM vw_BorrowingDetails`.
3. **Overview (1 min):** read the 4 insight cards aloud; they answer the brief's questions.
4. **Reading Analytics (2 min):** heatmap → click *18–25 × Technology* → show which books drive it. Switch to *% of age group*. Apply *6M* filter. Export CSV.
5. **Live transaction (1 min):** issue a book → go back to Overview, where *Currently issued* has increased. Try issuing to a member with overdue books → the stored procedure refuses.
6. **SQL Explorer (2 min):** walk through CTE, window functions and Question J; show *Definition stored in SQL Server*; copy a query into SSMS and run it.
7. **Privacy (30 s):** analytics never expose contact details; synthetic data.

---

## 19. FAQ

**Why Python/Flask if the project is about SQL Server?**
Browsers can't open a SQL Server connection, so a small server-side bridge is required. Flask is about 300 lines here and has **no business logic of its own**: rules live in T-SQL (constraints, views, stored procedures).

**Why views and stored procedures instead of writing all SQL in Python?**
Logic in the database is reusable from SSMS, Excel, Power BI or any other app, is pre-compiled, and keeps rules in one place. For example, `usp_IssueBook` enforces lending rules no matter which client calls it.

**Why "age at time of borrowing"?**
If we used today's age, a 2-year-old borrowing history would be re-labelled every year and trends would shift by themselves.

**Can I reset the demo data?**
Yes. Run `python init_db.py --reset` (or run `schema.sql` in SSMS). It rebuilds everything with fresh relative dates.

**How do I add my own real data?**
Use the app's forms, or `INSERT` in SSMS. Remove the sample-data section from `schema.sql` (between `<<SAMPLE DATA START>>` and `<<SAMPLE DATA END>>`) to build an empty database.

---

*LIBRORA · Microsoft SQL Server · T-SQL · Python Flask · pyodbc · Bootstrap 5 · Chart.js*
