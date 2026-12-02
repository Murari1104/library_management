# LIBRORA — Simple Project Guide

*Plain-language guide: setup, database, queries, how the dashboard connects, and viva answers.*
*(Online, editable version: https://claude.ai/artifact/AiNzyj8TUF6KWxdCz3E9E6)*

## 1. The big picture

LIBRORA stores library members, books and every borrowing in **one Microsoft SQL Server database**, and a web dashboard shows what different age groups like to read. Every number on the dashboard is calculated by a SQL query at the moment you open the page.

The project has exactly three pieces. Remember them as **Database → Bridge → Screen**:

| Piece | What it is | Where it lives in the project | Your one-line explanation |
| --- | --- | --- | --- |
| 1. Database | Microsoft SQL Server, database `LibraryManagement` | `database/schema.sql` | "All data and all the rules live here: tables, views, stored procedures." |
| 2. Bridge | A small Python program using **Flask** (web server) and **pyodbc** (SQL Server driver) | `backend/` folder, started by `run.bat` | "A browser can't talk to SQL Server directly, so this program receives the browser's request, runs the SQL, and sends back the rows." |
| 3. Screen | The dashboard: HTML, CSS, JavaScript, Bootstrap 5, Chart.js | `frontend/` folder, opened at http://localhost:5000 | "It only displays data and sends button clicks to the bridge. It stores nothing itself." |

```mermaid
flowchart LR
    D["Dashboard (browser)<br/>frontend/ · HTML, JS<br/>localhost:5000"] -- request --> F["Flask bridge<br/>backend/app.py, db.py<br/>pyodbc + ODBC driver"]
    F -- JSON --> D
    F -- SQL --> S[("SQL Server<br/>LibraryManagement<br/>4 tables · 4 views · 5 procedures")]
    S -- rows --> F
    M["SSMS<br/>you run queries here"] <-- same data --> S
```

Read it left to right: the dashboard asks the bridge, the bridge runs SQL on SQL Server, the rows come back as JSON. SSMS talks to the same SQL Server directly.

**The single most important sentence for your presentation:** there is only ONE copy of the data, inside SQL Server. The dashboard and SSMS are just two different windows looking at the same database, so a change made in one shows up in the other.

**If they ask "Why Python if you know Java?"** — the project brief asked for a lightweight local bridge. Flask is the Python equivalent of a tiny Spring Boot REST controller: each `@app.get("/api/...")` line in `app.py` is like a `@GetMapping` method. It has no business logic of its own; the logic is in SQL.

## 2. Setting it up on the office ThinkPad

You need **four things** on the office laptop. Check each one before the day you present; only item 1 usually needs IT's help.

| # | What | Needs admin? | How to check if you already have it |
| --- | --- | --- | --- |
| 1 | **SQL Server engine** (Express or Developer) | **Yes — ask IT** | Press Win+R, type `services.msc`, Enter. Look for **SQL Server (SQLEXPRESS)** or **SQL Server (MSSQLSERVER)**. If it is not in the list, it is not installed. |
| 2 | SSMS | Yes (you said it's installed) | Start menu → "SQL Server Management Studio" |
| 3 | Python 3.10 or newer | No, if you pick "Install for me only" | Open Command Prompt, type `python --version` |
| 4 | The project folder from GitHub | No | — |

**Warning — the trap that happened on your own laptop:** SSMS is only the *tool* for looking at a database. It is **not** the database server. Your home laptop had SSMS but no SQL Server; SQL Server 2022 Express had to be installed. The office laptop may have the same gap. If `services.msc` shows no "SQL Server (…)" service, send IT this message: *"Please install Microsoft SQL Server 2022 Express (free) with default settings and Windows Authentication for my user."*

Things you do **not** need to worry about on the office laptop:

- **No USB needed** — everything comes from GitHub.
- **No Git needed** — you can download the project as a ZIP from the GitHub website.
- **No internet for Python packages** — Flask, pyodbc and the rest are bundled inside the project in `backend/wheels/`, so setup installs them offline.
- **No ODBC driver install** — Windows always includes a basic driver called "SQL Server", and the app uses it automatically if the newer "ODBC Driver 18" is missing.

### Step A — get the project from GitHub

1. Open the repository page on github.com → green **Code** button → **Download ZIP**.
2. Right-click the ZIP → **Extract All** → extract to `C:\Users\<you>\Documents\`. You get a folder like `library_management-main`.

(If Git *is* installed: `git clone https://github.com/Murari1104/library_management.git` does the same.)

### Step B — install Python without admin (only if `python --version` fails)

Download Python 3.12 from python.org. In the installer **tick "Add python.exe to PATH"**, untick "Use admin privileges when installing py.exe", then click **Install Now**. This installs for your user only and normally needs no admin. If the company blocks installers, ask IT for Python too.

### Step C — one-time setup

1. Open the `library_management-main` folder.
2. Double-click **`setup.bat`**. It creates a private Python environment, installs the bundled packages, finds your SQL Server, and asks you to type **YES** to create the database with sample data.
3. When it says *Setup complete*, double-click **`run.bat`**. The dashboard opens at **http://localhost:5000**.

If double-clicking `.bat` files is blocked, open Command Prompt in the folder and type `setup.bat`, then `run.bat`.

### Step D — connect SSMS

Open SSMS → Connect dialog → **Server name** = `localhost\SQLEXPRESS` (or `localhost` if IT installed a default instance; the exact name is printed by `setup.bat` and saved in `backend\.env`) → Authentication = **Windows Authentication** → tick **Trust Server Certificate** → **Connect**.

## 3. Running it every day, and the presentation order

After the one-time setup, starting LIBRORA is one double-click: **`run.bat`**. A black window opens (that is the bridge running — keep it open) and the dashboard opens in the browser. Closing the black window stops the dashboard; SQL Server itself keeps running as a Windows service.

| I want to… | Do this |
| --- | --- |
| Start the dashboard | Double-click `run.bat` → http://localhost:5000 |
| Stop the dashboard | Close the black window |
| Reset to clean sample data | Double-click `setup_unattended.bat` (about 20 seconds; no questions) |
| See the data in SQL | SSMS → File → Open → `database\presentation_demo.sql` |
| Run one query in SSMS | Highlight just that query with the mouse → press **F5** |

**Presentation order (about 10 minutes):**

1. **SSMS first.** Open `presentation_demo.sql`. Run STEP 1 → shows the 4 tables, 4 views, 5 procedures and the row counts. Expand *Databases → LibraryManagement → Tables* in Object Explorer.
2. **Raw data.** Run STEP 2 (each table) and STEP 3 (age is calculated, not stored).
3. **Answers.** Run STEP 4: which age group borrows most, and each age group's favourite category.
4. **Dashboard.** Double-click `run.bat`. Walk through Overview → Reading Analytics (click a heatmap cell) → Members (click a member) → SQL Explorer.
5. **Live proof.** In *Issue & Return*, issue a book. Switch to SSMS and run STEP 5: the new borrowing is the top row. Return it in the dashboard, run STEP 5 again: it now says `Returned`.
6. **Rules live in SQL.** Try to issue a book to a member who has an overdue book → the dashboard shows *"Member has overdue books"*. Explain: "That message comes from my stored procedure `usp_IssueBook`, not from the website."

## 4. The database: 4 tables

The database `LibraryManagement` has **4 tables**. Three hold "things" (members, categories, books) and one holds "events" (every time a book is borrowed). All of it is created by one file, `database/schema.sql`.

| Table | One row = | Rows in sample data | Primary key | Links to |
| --- | --- | --- | --- | --- |
| `Members` | one library member | 164 | `MemberID` | — |
| `Categories` | one genre (Education, Technology…) | 10 | `CategoryID` | — |
| `Books` | one book **title** (with `TotalCopies` physical copies) | 80 | `BookID` | `CategoryID` → Categories |
| `BookTransactions` | one borrowing (issue → return) | about 1,850 | `TransactionID` | `BookID` → Books, `MemberID` → Members |

**Columns of each table:**

- **Members:** MemberID (auto number), FullName, Email (unique), DateOfBirth, Phone, JoinedDate, MemberStatus (Active / Inactive / Suspended), CreatedAt.
- **Categories:** CategoryID, CategoryName (unique), Description.
- **Books:** BookID, Title, Author, ISBN (unique), CategoryID, Publisher, PublishedYear, TotalCopies, CreatedAt.
- **BookTransactions:** TransactionID, BookID, MemberID, IssueDate, DueDate, ReturnDate (empty while the book is still out), TransactionStatus (Issued / Returned).

**How the tables are joined:**

- One **Category** has many **Books** (`Books.CategoryID` → `Categories.CategoryID`).
- One **Book** is borrowed many times, and one **Member** borrows many times. `BookTransactions` sits in the middle and links them (`BookID` and `MemberID` are **foreign keys**).

```mermaid
erDiagram
    Categories ||--o{ Books : contains
    Books ||--o{ BookTransactions : "is borrowed in"
    Members ||--o{ BookTransactions : borrows
```

**Rules (constraints) enforced by SQL Server itself:**

| Constraint | Example | Why |
| --- | --- | --- |
| PRIMARY KEY | `PK_Members` on MemberID | every row has a unique ID |
| UNIQUE | `UQ_Members_Email`, `UQ_Books_ISBN` | no two members with the same email |
| FOREIGN KEY | `FK_Tx_Books`, `FK_Tx_Members`, `FK_Books_Categories` | a borrowing can't point to a book that doesn't exist; a borrowed book can't be deleted |
| CHECK | `CK_Members_Status`, `CK_Tx_DueDate` | status must be from the list; due date can't be before issue date |
| DEFAULT | `DF_Members_JoinedDate` = today | missing values filled automatically |

**Three design decisions to explain (examiners love these):**

1. **Age is never stored.** Only DateOfBirth is stored; age is calculated by the function `fn_AgeGroup` every time, so it is always correct.
2. **"Overdue" is never stored.** A book is overdue when `TransactionStatus = 'Issued'` and `DueDate` is before today. It is calculated in the view `vw_BorrowingDetails`, so it can't go out of date overnight.
3. **History is never deleted.** Returned borrowings stay in `BookTransactions` forever, because all the analytics are calculated from them.

**Indexes** (make searches fast): `IX_Tx_MemberID`, `IX_Tx_BookID`, `IX_Tx_IssueDate`, `IX_Books_CategoryID`, and a *filtered* index `IX_Tx_OpenLoans` that covers only books currently issued.

**Sample data:** all 164 members are fake (emails end in `@example.com`, phones start `+91 00000`). Dates are stored as "N days before today", so the data always looks recent whenever you install it.

## 5. Where and how to run queries (SSMS)

All queries run in **SSMS → a query window**. There are ready-made query files in the project; you never need to type queries from memory.

| File | What's inside | When to use |
| --- | --- | --- |
| `database/presentation_demo.sql` | 7 short steps for the demo (tables, raw data, answers, live-sync proof) | During the presentation |
| `database/analytics_queries.sql` | All 23 queries from the SQL Explorer page, each with a WHAT / WHY comment | When someone asks "show me the query for X" |
| `database/schema.sql` | Creates everything (tables, views, procedures, sample data). **Running it deletes and rebuilds the database.** | Only to reset |

**How to run a query — step by step:**

1. Open SSMS and connect (Server `localhost\SQLEXPRESS`, Windows Authentication, tick Trust Server Certificate).
2. **File → Open → File…** and pick one of the files above (or click **New Query** to type your own).
3. Check the database drop-down in the toolbar says **LibraryManagement** (the files start with `USE LibraryManagement;` which sets it for you).
4. **Highlight** the query you want with the mouse, then press **F5** (or click **Execute**). Only the highlighted part runs.
5. The result appears in the **Results** grid at the bottom. The **Messages** tab shows errors or "(N rows affected)".

**Copy-paste queries to see each table:**

```sql
USE LibraryManagement;

SELECT * FROM dbo.Members;            -- all 164 members
SELECT * FROM dbo.Categories;         -- the 10 genres
SELECT * FROM dbo.Books;              -- the 80 book titles
SELECT * FROM dbo.BookTransactions;   -- every borrowing

-- the same data, already joined and with age group + overdue status calculated
SELECT TOP 20 * FROM dbo.vw_BorrowingDetails ORDER BY IssueDate DESC;

-- books with live availability
SELECT * FROM dbo.vw_BookInventory ORDER BY TimesBorrowed DESC;

-- members with age, totals and favourite category
SELECT * FROM dbo.vw_MemberReadingSummary ORDER BY TotalBorrowed DESC;

-- the KPI numbers on the dashboard cards
EXEC dbo.usp_DashboardSummary;
```

**Without typing anything:** in Object Explorer expand *Databases → LibraryManagement → Tables*, right-click `dbo.Members` → **Select Top 1000 Rows**. SSMS writes and runs the SELECT for you.

**To see how a view or procedure is written:** expand *Views* or *Programmability → Stored Procedures*, right-click it → **Script View as → CREATE To → New Query Editor Window**. Or in the dashboard's SQL Explorer, open "Views" or "Stored procedures" and click *Definition stored in SQL Server*.

## 6. Views, function and stored procedures — what each is for

On top of the 4 tables there are **4 views, 1 function and 5 stored procedures**. Simple definitions to say out loud:

- **View** = a saved SELECT query with a name. You query it like a table, but it stores no data; it runs its SELECT every time. *Why:* hide complicated joins behind a simple name, and control which columns people see.
- **Function** = a reusable piece of SQL that takes inputs and returns a result.
- **Stored procedure** = a saved, named program inside SQL Server that can take parameters, check rules and change data. Called with `EXEC`. *Why:* rules live in the database, it's pre-compiled, and parameters make it safe from SQL injection.

| Object | Type | What it does (plain words) | Who uses it |
| --- | --- | --- | --- |
| `fn_AgeGroup(@DateOfBirth, @AsOfDate)` | Inline table-valued function | Calculates exact age from date of birth and puts it in a group: Under 13, 13-17, 18-25, 26-35, 36-50, 51+ (uses `CASE`) | Both views below that need age |
| `vw_MemberProfile` | View | Every member + their **current** age and age group | Members page, demographics chart |
| `vw_BorrowingDetails` | View | **The main analytics view.** Every borrowing joined with its book, category and member, plus age group *at the time of borrowing*, overdue status and days overdue. Has **no email/phone/DOB** (privacy) | Almost every chart, transaction history |
| `vw_BookInventory` | View | Every book with copies issued, copies available, times borrowed, unique readers (LEFT JOIN so never-borrowed books show 0) | Book Inventory page, issue form |
| `vw_MemberReadingSummary` | View | Every member with total borrowed, on loan, overdue count and **favourite category** (picked with `ROW_NUMBER`) | Members page, profile drawer |
| `usp_IssueBook` | Stored procedure | Issues a book after checking 5 rules: member exists and is Active, no overdue books, fewer than 5 books on loan, doesn't already have this title, a copy is available. Uses a transaction so two people can't take the last copy. | *Issue & Return* page |
| `usp_ReturnBook` | Stored procedure | Marks a loan returned, refuses if already returned, reports days late | *Return* button |
| `usp_GetMemberProfile` | Stored procedure | Returns **3 result sets** at once: member summary, category preferences, borrowing history | Member profile drawer |
| `usp_ReadingPreferencesByAgeGroup` | Stored procedure | Top category for each age group using `RANK()`; optional date and category filters | Reading Analytics section A, SQL Explorer |
| `usp_DashboardSummary` | Stored procedure | All 6 KPI card numbers in one call | Overview cards, Issue & Return counters |

**Likely question: "Why age at the time of borrowing?"** If a 17-year-old borrowed a book last year and is 18 today, that borrowing should still count as a *13-17* borrowing. Otherwise old history would move between groups every birthday and trends would change by themselves.

**Likely question: "Why do the rules sit in a stored procedure and not in the website?"** Because any program that issues a book (the dashboard, SSMS, a future mobile app) must follow the same rules. Putting them in SQL Server makes them impossible to bypass.

## 7. Which SQL concepts are used where

Use this table when someone asks *"Where did you use X?"* The **SQL Explorer** numbers (1–13) and **Questions A–J** are the same list in the dashboard's SQL Explorer page and in `database/analytics_queries.sql`.

| SQL concept | One-line meaning | Where it is used in LIBRORA |
| --- | --- | --- |
| SELECT + WHERE | pick columns, keep matching rows | SQL Explorer #1 (active members joined in last 6 months); every filter on the dashboard |
| ORDER BY | sort | #2 (newest books first); every table on the dashboard |
| GROUP BY + HAVING | one row per group; HAVING filters groups | #3 (titles per category, HAVING ≥ 7); Question E (members with more than 5 books: `HAVING COUNT(*) > 5`) |
| COUNT / SUM | count rows / add numbers | #4 (library totals); `SUM(CASE WHEN …)` counts issued vs returned in `vw_BookInventory` and `usp_DashboardSummary` |
| COUNT(DISTINCT …) | count unique values | "unique readers" everywhere; Question F |
| INNER JOIN | rows that match in both tables | #5; the view `vw_BorrowingDetails` joins BookTransactions + Books + Categories + Members |
| LEFT JOIN | keep every row on the left, even with no match | #6 (least borrowed books incl. never borrowed); Question H (members who never borrowed: `LEFT JOIN … WHERE t.TransactionID IS NULL`); `vw_BookInventory`; Popular categories chart |
| DATEDIFF | difference between two dates | `fn_AgeGroup` (age in years); `DaysOverdue` in `vw_BorrowingDetails`; #7 (average days kept) |
| CASE | if / else inside SQL | `fn_AgeGroup` (age → group label); `EffectiveStatus` (Returned / Overdue / Issued) in `vw_BorrowingDetails`; #8 |
| **Subquery** | a query inside another query | see the list just below |
| CTE (`WITH … AS`) | a named temporary result used by the next query | #10 (month-over-month); `vw_MemberReadingSummary`; `usp_ReadingPreferencesByAgeGroup`; Questions A and J |
| ROW_NUMBER() | number rows 1, 2, 3 inside each group | favourite category in `vw_MemberReadingSummary`; Question J; #11; "Top 3 books per age group" on the dashboard |
| RANK() / DENSE_RANK() | ranking that handles ties | `usp_ReadingPreferencesByAgeGroup` (RANK); #11 shows all three side by side |
| LAG() | value from the previous row | #10 (this month vs last month) |
| SUM() OVER () | a total next to every row | percentage share in Question B and the Popular categories table |
| TOP … WITH TIES | first N rows, plus anything tied with the last | Question D (top 5 books) |
| NOT EXISTS | "there is no matching row" | Question I (books never borrowed) |
| CROSS APPLY | run a function once per row | both views call `fn_AgeGroup` this way |
| Views | saved query | 4 views (section 6); #12 |
| Stored procedures | saved program with parameters | 5 procedures (section 6); #13 |
| Transaction + locks | all-or-nothing change | `usp_IssueBook`: `BEGIN TRANSACTION … COMMIT` with `UPDLOCK` so the last copy can't be issued twice |
| OFFSET … FETCH | paging | Transaction History page (25 rows per page) |

**Where subqueries are used (people often ask this one):**

1. **SQL Explorer #9 — in HAVING:** members who borrow more than the average member. The inner query calculates the average; the outer query compares every member to it.
2. **Question A — correlated subquery:** for each age group, keep the category whose count equals `(SELECT MAX(…) FROM Counts c2 WHERE c2.AgeGroup = c.AgeGroup)`. "Correlated" means the inner query uses a value from the outer row.
3. **Question I — NOT EXISTS:** `WHERE NOT EXISTS (SELECT 1 FROM BookTransactions t WHERE t.BookID = b.BookID)`.
4. **Views — derived tables in a JOIN:** `vw_BookInventory` and `vw_MemberReadingSummary` LEFT JOIN to a `(SELECT … GROUP BY BookID)` subquery that pre-counts loans.
5. **Stored procedures — scalar subqueries:** `usp_DashboardSummary` builds each KPI with `(SELECT COUNT(*) FROM …)`; `usp_IssueBook` uses `IF (SELECT COUNT(*) …) >= @MaxLoans` to check the 5-book limit.

## 8. How the dashboard connects to SQL Server

The browser never talks to SQL Server. It talks to the Flask bridge over HTTP, and the bridge talks to SQL Server through **pyodbc + an ODBC driver**, using **Windows Authentication** (no password). Every page load is a fresh round trip.

**The connection settings** live in `backend/.env` (created by setup, not uploaded to GitHub):

```
DB_SERVER=localhost\SQLEXPRESS
DB_NAME=LibraryManagement
DB_DRIVER=ODBC Driver 18 for SQL Server
DB_TRUSTED_CONNECTION=yes
```

`backend/db.py` turns these into a **connection string** (the same idea as a JDBC URL in Java):

```
DRIVER={ODBC Driver 18 for SQL Server};SERVER=localhost\SQLEXPRESS;DATABASE=LibraryManagement;Trusted_Connection=yes;Encrypt=yes;TrustServerCertificate=yes;
```

**One request, start to finish — example: opening the Overview page**

1. You open http://localhost:5000. Flask (`app.py`) sends back `frontend/index.html` plus the CSS and JavaScript files.
2. The JavaScript in `frontend/js/pages/overview.js` calls `API.get("/api/dashboard/summary")`. That is an HTTP GET request to the bridge (see `frontend/js/api.js`, which uses the browser's `fetch`).
3. In `backend/app.py` the route `@app.get("/api/dashboard/summary")` runs and calls `analytics.dashboard_summary()` in `backend/queries/analytics.py`.
4. That function calls `query_one("EXEC dbo.usp_DashboardSummary")` in `backend/db.py`.
5. `db.py` opens a connection with `pyodbc.connect(connection_string)`, executes the SQL, reads the rows, and closes the connection.
6. SQL Server runs the stored procedure and returns one row of numbers.
7. `db.py` converts the row into a Python dictionary; Flask turns it into **JSON** like `{"TotalMembers":164, "OverdueBooks":20, …}`.
8. The JavaScript receives the JSON and draws the KPI cards (and Chart.js draws the charts).

```mermaid
sequenceDiagram
    participant B as Browser (overview.js)
    participant F as Flask (app.py)
    participant Q as queries/analytics.py + db.py
    participant S as SQL Server
    B->>F: GET /api/dashboard/summary
    F->>Q: analytics.dashboard_summary()
    Q->>S: EXEC dbo.usp_DashboardSummary (pyodbc)
    S-->>Q: 1 row of KPI numbers
    Q-->>F: Python dict
    F-->>B: JSON
    B->>B: draw KPI cards and charts
```

**Where each kind of SQL lives in the code:**

| File | SQL inside |
| --- | --- |
| `backend/queries/analytics.py` | All dashboard charts: age groups, categories, heatmap, top books, demographics, monthly trends |
| `backend/queries/members.py` | Member list, add, edit, delete, profile (`EXEC usp_GetMemberProfile`) |
| `backend/queries/books.py` | Book inventory, add, edit, delete |
| `backend/queries/categories.py` | Category cards, add, edit, delete |
| `backend/queries/transactions.py` | Issue (`EXEC usp_IssueBook`), return (`EXEC usp_ReturnBook`), history with paging |
| `backend/queries/sql_explorer.py` | The 23 showcase queries + the read-only console |
| `backend/db.py` | No SQL of its own — only connects, runs, and converts results |

**Safety point to mention:** every value from the screen (a search word, a date filter, a member ID) is sent as a **parameter** (`?` placeholder), never glued into the SQL text. That is what protects against SQL injection — the same idea as `PreparedStatement` in Java JDBC.

## 9. How an update flows (and why SSMS sees it instantly)

A change made on the dashboard is written to SQL Server **immediately** — there is no copy, no cache and no "save" step. SSMS shows it the next time you run a query; the dashboard shows changes made in SSMS when you press **Refresh**.

**Example: issuing a book, step by step**

1. On *Issue & Return* you pick a member and a book and click **Issue book**.
2. `frontend/js/pages/circulation.js` sends `POST /api/transactions/issue` with `{"MemberID": 12, "BookID": 9, "LoanDays": 14}`.
3. `backend/app.py` → `transactions.issue_book()` runs `EXEC dbo.usp_IssueBook @BookID = ?, @MemberID = ?, @LoanDays = ?`.
4. Inside SQL Server the procedure checks the 5 rules. If one fails it stops with an error such as *"Member has overdue books"* and nothing is saved; the dashboard shows that message.
5. If all rules pass it runs `INSERT INTO dbo.BookTransactions (…) VALUES (…)` inside a transaction and `COMMIT`s. **The row now exists in the table.**
6. The dashboard reloads the open loans and counters, which runs fresh SELECTs — so "Currently issued" goes up by 1.
7. In SSMS, `SELECT TOP 5 * FROM dbo.BookTransactions ORDER BY TransactionID DESC;` shows the new row at the top.

**Every dashboard action and the SQL it runs:**

| You click… | SQL that runs | Table changed | See it in SSMS with |
| --- | --- | --- | --- |
| Issue book | `EXEC usp_IssueBook` → INSERT | BookTransactions (new row, status Issued) | `SELECT TOP 5 * FROM BookTransactions ORDER BY TransactionID DESC` |
| Return | `EXEC usp_ReturnBook` → UPDATE | BookTransactions (ReturnDate filled, status Returned) | same query |
| Add member | `INSERT INTO Members …` | Members | `SELECT TOP 5 * FROM Members ORDER BY MemberID DESC` |
| Edit member | `UPDATE Members SET … WHERE MemberID = ?` | Members | `SELECT * FROM Members WHERE MemberID = <id>` |
| Delete member | `DELETE FROM Members WHERE MemberID = ?` (only if they never borrowed) | Members | same |
| Add / edit / delete book | `INSERT` / `UPDATE` / `DELETE` on Books (delete only if never borrowed) | Books | `SELECT TOP 5 * FROM Books ORDER BY BookID DESC` |
| Add / edit / delete category | `INSERT` / `UPDATE` / `DELETE` on Categories (delete only if it has no books) | Categories | `SELECT * FROM Categories` |

**Why some deletes are refused:** a member or book with borrowing history is protected by a **foreign key** in SQL Server and by a check in the code. The dashboard explains: set the member to *Inactive* (or the book's copies to 0) instead. This keeps the history that every chart is built from.

**The other direction:** run `EXEC dbo.usp_IssueBook @BookID = 9, @MemberID = 1;` in SSMS, then press **Refresh** in the dashboard — the new loan appears there too. Same database, two windows.

## 10. Questions you may be asked — with answers

**Project and design**

1. **What is the main goal?** Not just managing books: analysing who borrows what, to understand reading preferences by age group. Every insight is calculated from real borrowing records in SQL Server.
2. **How many tables, and why those?** Four. Members, Categories and Books describe things; BookTransactions records events (each borrowing). This is a normalised design: each fact is stored once and joined when needed.
3. **What is normalisation here?** Category names are stored once in Categories; Books store only the CategoryID. If a category is renamed, it changes in one place.
4. **Primary key vs foreign key?** A primary key uniquely identifies a row (MemberID). A foreign key in another table points to it (BookTransactions.MemberID) and SQL Server refuses values that don't exist.
5. **Why not store age?** Age changes every year; date of birth doesn't. Age is calculated with DATEDIFF in `fn_AgeGroup`, subtracting 1 if this year's birthday hasn't come yet.
6. **How do you know a book is overdue?** Status is Issued and DueDate is before today — calculated in the view `vw_BorrowingDetails`, never stored.
7. **How do you know how many copies are available?** TotalCopies minus the number of loans with status Issued — calculated in `vw_BookInventory`.

**SQL**

8. **Difference between WHERE and HAVING?** WHERE filters rows before grouping; HAVING filters groups after GROUP BY (example: `HAVING COUNT(*) > 5` in Question E).
9. **INNER vs LEFT JOIN?** INNER keeps only matches. LEFT keeps every row from the left table; unmatched rows get NULLs. I use LEFT JOIN to find members who never borrowed (Question H).
10. **What is a CTE?** A named temporary result defined with `WITH name AS (…)`, used by the next query. It makes long queries readable (Question J).
11. **ROW_NUMBER vs RANK vs DENSE_RANK?** For tied values: ROW_NUMBER gives 1,2,3; RANK gives 1,1,3; DENSE_RANK gives 1,1,2. SQL Explorer #11 shows all three.
12. **What is a view and why use one?** A saved SELECT with a name. It hides complex joins, keeps logic in one place, and can hide private columns — `vw_BorrowingDetails` has no email or phone.
13. **What is a stored procedure and why use one?** A saved program in SQL Server with parameters. Library rules live in `usp_IssueBook`, so no client can bypass them; parameters prevent SQL injection.
14. **What is a transaction?** A group of statements that all succeed or all fail. `usp_IssueBook` checks availability and inserts inside one transaction with locks, so two librarians can't issue the last copy at the same moment.
15. **What indexes did you create and why?** On foreign keys and dates (`IX_Tx_MemberID`, `IX_Tx_BookID`, `IX_Tx_IssueDate`) because the analytics filter and join on them; plus a filtered index on open loans only.
16. **Where did you use a subquery?** SQL Explorer #9 (members above the average, subquery in HAVING), Question A (correlated subquery), Question I (NOT EXISTS), and scalar subqueries in `usp_DashboardSummary`.

**Connection and frontend**

17. **How does the frontend connect to the database?** It doesn't directly. The browser calls REST URLs like `/api/analytics/categories`; the Flask bridge runs the SQL through pyodbc and an ODBC driver and returns JSON; JavaScript draws the charts.
18. **What authentication do you use?** Windows Authentication (`Trusted_Connection=yes`): SQL Server trusts the logged-in Windows user, so no password is stored. SQL logins are also supported via `backend/.env`.
19. **Is anything hard-coded?** No. Every number comes from a query when the page loads. Issue a book and the numbers change immediately.
20. **How do changes in the dashboard reach SSMS?** There is only one database. The dashboard runs INSERT / UPDATE / DELETE directly on it, so SSMS sees the change on its next query.
21. **How do you protect against SQL injection?** Every user value is passed as a parameter (`?`), never concatenated into SQL. The SQL console also only allows read-only SELECTs and rolls everything back.
22. **How do you handle privacy?** Email and date of birth are used only for administration and age grouping. Analytics views and CSV exports never include email, phone or date of birth. All sample data is synthetic (`@example.com`).
23. **Can it run on another computer?** Yes: download from GitHub, run `setup.bat` (it finds SQL Server, creates the database and sample data), then `run.bat`.

**If you don't know an answer:** say *"Let me show you"* and open the matching query in SQL Explorer — every query has a *What it does* and *Why it's used* box on screen.

## 11. If something goes wrong

| What you see | What it means | Fix |
| --- | --- | --- |
| Setup says *Could not find SQL Server automatically* | The SQL Server **engine** isn't installed or isn't running (SSMS alone isn't enough) | `services.msc` → start *SQL Server (SQLEXPRESS)*; if it's not listed, ask IT to install SQL Server 2022 Express |
| `'python' is not recognized` | Python not installed or not on PATH | Install Python with "Add python.exe to PATH" ticked (section 2, Step B) |
| `Unable to create process using '…python.exe'` | The `py` launcher points to a deleted Python | Use `setup_unattended.bat` — it finds a working Python automatically |
| Sidebar shows **Not connected** / "Can't reach SQL Server" | SQL Server service stopped, or wrong server name | Start the service; check `DB_SERVER` in `backend\.env` matches the name you use in SSMS |
| `Login failed for user` | Your Windows user has no access to that SQL Server | Ask IT to add your Windows user as a login, or use a SQL login in `backend\.env` (`DB_TRUSTED_CONNECTION=no`, `DB_USER`, `DB_PASSWORD`) |
| Page says "Cannot reach the Librora server" | The black `run.bat` window was closed | Double-click `run.bat` again |
| `Address already in use` / port 5000 busy | Another program uses port 5000 | Add `APP_PORT=5050` to `backend\.env`, open http://localhost:5050 |
| SSMS: *certificate chain was issued by an authority that is not trusted* | Encryption certificate check | Tick **Trust Server Certificate** in the SSMS Connect dialog |
| Reset says *Cannot drop database … in use* | An SSMS window is using the database | Close SSMS query windows, then reset again |
| `.bat` files won't run | Company policy blocks double-click | Open Command Prompt in the folder and type `setup.bat` / `run.bat` |

The full technical reference (every file, API endpoint and query) is in **`README.md`** at the root of the repository.
