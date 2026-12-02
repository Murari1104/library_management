"""
sql_explorer.py — the query catalogue shown on the SQL Explorer page.

Each entry has:
    id, group, concept, title, sql, what (what it does), why (why it is used)
    definition_of (optional) -> the page also shows the real CREATE VIEW /
                                 CREATE PROCEDURE text read from SQL Server.

The SAME list is written to database/analytics_queries.sql by
    python backend/export_queries.py
so you can run every query in SSMS too.

The console at the bottom of the page accepts read-only SELECT queries.
"""

import re

from db import DatabaseError, query_one, query_with_columns

CONCEPTS = "SQL concepts"
QUESTIONS = "Business questions"

QUERIES = [
    # ======================================================================
    # PART 1 — SQL CONCEPTS
    # ======================================================================
    {
        "id": "select-where", "group": CONCEPTS, "concept": "SELECT & WHERE",
        "title": "Active members who joined in the last 6 months",
        "what": "Reads chosen columns from Members and keeps only rows that match two conditions joined with AND.",
        "why": "Filtering at the database is the basis of every report: the server sends back only the rows we need. "
               "Email is deliberately not selected because this list does not need it.",
        "sql": """SELECT MemberID,
       FullName,
       JoinedDate,
       MemberStatus
FROM   dbo.Members
WHERE  MemberStatus = 'Active'
  AND  JoinedDate  >= DATEADD(MONTH, -6, CAST(GETDATE() AS DATE))
ORDER BY JoinedDate DESC;""",
    },
    {
        "id": "order-by", "group": CONCEPTS, "concept": "ORDER BY",
        "title": "Newest books first, then alphabetical",
        "what": "Sorts books by PublishedYear (newest first) and breaks ties by Title A–Z. TOP limits the output to 15 rows.",
        "why": "Multi-column sorting gives a stable, predictable order — used for 'new arrivals' lists.",
        "sql": """SELECT TOP (15)
       Title,
       Author,
       PublishedYear,
       TotalCopies
FROM   dbo.Books
ORDER BY PublishedYear DESC,   -- newest first
         Title         ASC;    -- tie-breaker""",
    },
    {
        "id": "group-by", "group": CONCEPTS, "concept": "GROUP BY & HAVING",
        "title": "Titles and copies per category (categories with 7+ titles)",
        "what": "Collapses books into one row per category, counts titles and sums copies. HAVING filters the groups after aggregation.",
        "why": "WHERE filters rows before grouping, HAVING filters groups after grouping — a key difference examiners like to ask about.",
        "sql": """SELECT c.CategoryName,
       COUNT(b.BookID)    AS Titles,
       SUM(b.TotalCopies) AS Copies
FROM   dbo.Categories AS c
INNER JOIN dbo.Books  AS b ON b.CategoryID = c.CategoryID
GROUP BY c.CategoryName
HAVING COUNT(b.BookID) >= 7
ORDER BY Copies DESC;""",
    },
    {
        "id": "count-sum", "group": CONCEPTS, "concept": "COUNT & SUM",
        "title": "Library-wide borrowing totals",
        "what": "COUNT(*) counts all loans, SUM(CASE …) counts loans in a given state, COUNT(DISTINCT …) counts unique members and titles.",
        "why": "Conditional aggregation (SUM + CASE) produces several KPIs in one table scan instead of several queries.",
        "sql": """SELECT COUNT(*)                                                       AS TotalBorrowings,
       SUM(CASE WHEN TransactionStatus = 'Returned' THEN 1 ELSE 0 END) AS Returned,
       SUM(CASE WHEN TransactionStatus = 'Issued'   THEN 1 ELSE 0 END) AS OnLoanNow,
       COUNT(DISTINCT MemberID)                                       AS UniqueReaders,
       COUNT(DISTINCT BookID)                                         AS UniqueTitlesBorrowed
FROM   dbo.BookTransactions;""",
    },
    {
        "id": "inner-join", "group": CONCEPTS, "concept": "INNER JOIN",
        "title": "Latest 15 borrowings with book, category and member",
        "what": "Joins four tables on their keys so each loan shows the book title, its category and the member's name.",
        "why": "Data is stored once per table (normalised); joins put it back together for display. INNER JOIN keeps only matching rows.",
        "sql": """SELECT TOP (15)
       t.TransactionID,
       t.IssueDate,
       b.Title,
       c.CategoryName,
       m.FullName AS Member,
       t.TransactionStatus
FROM   dbo.BookTransactions AS t
INNER JOIN dbo.Books      AS b ON b.BookID     = t.BookID
INNER JOIN dbo.Categories AS c ON c.CategoryID = b.CategoryID
INNER JOIN dbo.Members    AS m ON m.MemberID   = t.MemberID
ORDER BY t.IssueDate DESC, t.TransactionID DESC;""",
    },
    {
        "id": "left-join", "group": CONCEPTS, "concept": "LEFT JOIN",
        "title": "Least borrowed books (including never borrowed)",
        "what": "Keeps EVERY book from the left table; books with no loans get NULLs from the right side, which COUNT turns into 0.",
        "why": "An INNER JOIN would silently drop unpopular books. LEFT JOIN is how we find gaps in the collection.",
        "sql": """SELECT TOP (15)
       b.Title,
       c.CategoryName,
       COUNT(t.TransactionID) AS TimesBorrowed   -- COUNT(column) ignores NULLs
FROM   dbo.Books AS b
INNER JOIN dbo.Categories      AS c ON c.CategoryID = b.CategoryID
LEFT  JOIN dbo.BookTransactions AS t ON t.BookID    = b.BookID
GROUP BY b.Title, c.CategoryName
ORDER BY TimesBorrowed ASC, b.Title;""",
    },
    {
        "id": "datediff", "group": CONCEPTS, "concept": "DATEDIFF",
        "title": "Average days kept and late returns per category",
        "what": "DATEDIFF(DAY, IssueDate, ReturnDate) measures how long each returned book was kept; comparing ReturnDate with DueDate finds late returns.",
        "why": "Date arithmetic powers overdue tracking and shows which categories are read slowly (long books) or returned late.",
        "sql": """SELECT c.CategoryName,
       CAST(AVG(1.0 * DATEDIFF(DAY, t.IssueDate, t.ReturnDate)) AS DECIMAL(6,1)) AS AvgDaysKept,
       SUM(CASE WHEN t.ReturnDate > t.DueDate THEN 1 ELSE 0 END)           AS LateReturns,
       COUNT(*)                                                            AS ReturnedLoans
FROM   dbo.BookTransactions AS t
INNER JOIN dbo.Books      AS b ON b.BookID     = t.BookID
INNER JOIN dbo.Categories AS c ON c.CategoryID = b.CategoryID
WHERE  t.TransactionStatus = 'Returned'
GROUP BY c.CategoryName
ORDER BY AvgDaysKept DESC;""",
    },
    {
        "id": "case", "group": CONCEPTS, "concept": "CASE",
        "title": "Members per age group (age calculated from date of birth)",
        "what": "Calculates each member's exact age from DateOfBirth, then a CASE expression maps the age to a group label and a sort key.",
        "why": "Age is never stored (it changes every year). DATEDIFF(YEAR) only counts year boundaries, so we subtract 1 if this year's birthday hasn't happened yet.",
        "sql": """SELECT AgeGroup, COUNT(*) AS Members
FROM (
    SELECT CASE
               WHEN a.Age < 13              THEN 'Under 13'
               WHEN a.Age BETWEEN 13 AND 17 THEN '13-17'
               WHEN a.Age BETWEEN 18 AND 25 THEN '18-25'
               WHEN a.Age BETWEEN 26 AND 35 THEN '26-35'
               WHEN a.Age BETWEEN 36 AND 50 THEN '36-50'
               ELSE '51+'
           END AS AgeGroup,
           CASE
               WHEN a.Age < 13 THEN 1 WHEN a.Age <= 17 THEN 2 WHEN a.Age <= 25 THEN 3
               WHEN a.Age <= 35 THEN 4 WHEN a.Age <= 50 THEN 5 ELSE 6
           END AS SortKey
    FROM dbo.Members AS m
    CROSS APPLY (
        SELECT DATEDIFF(YEAR, m.DateOfBirth, CAST(GETDATE() AS DATE))
             - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, m.DateOfBirth, CAST(GETDATE() AS DATE)), m.DateOfBirth)
                         > CAST(GETDATE() AS DATE) THEN 1 ELSE 0 END AS Age
    ) AS a
) AS x
GROUP BY AgeGroup, SortKey
ORDER BY SortKey;""",
    },
    {
        "id": "subquery", "group": CONCEPTS, "concept": "Subquery",
        "title": "Members who borrow more than the average member",
        "what": "The inner query computes the average number of loans per member; HAVING compares each member's count against it.",
        "why": "Subqueries let one query use the result of another — here a dynamic threshold instead of a hard-coded number.",
        "sql": """SELECT m.MemberID,
       m.FullName,
       COUNT(*) AS Borrowings
FROM   dbo.Members AS m
INNER JOIN dbo.BookTransactions AS t ON t.MemberID = m.MemberID
GROUP BY m.MemberID, m.FullName
HAVING COUNT(*) > (
        SELECT AVG(CAST(PerMember AS DECIMAL(10,2)))      -- average loans per borrowing member
        FROM (SELECT COUNT(*) AS PerMember
              FROM dbo.BookTransactions
              GROUP BY MemberID) AS s
       )
ORDER BY Borrowings DESC;""",
    },
    {
        "id": "cte", "group": CONCEPTS, "concept": "Common Table Expression",
        "title": "Month-over-month change in borrowings",
        "what": "The CTE 'Monthly' first totals loans per month; the outer query reads it like a table and uses LAG to fetch the previous month.",
        "why": "CTEs split a complex query into named, readable steps — far easier to explain and debug than nested subqueries.",
        "sql": """WITH Monthly AS (
    SELECT DATEFROMPARTS(YEAR(IssueDate), MONTH(IssueDate), 1) AS MonthStart,
           COUNT(*)                                            AS Borrowings
    FROM   dbo.BookTransactions
    GROUP BY DATEFROMPARTS(YEAR(IssueDate), MONTH(IssueDate), 1)
)
SELECT FORMAT(MonthStart, 'yyyy-MM')                        AS [Month],
       Borrowings,
       LAG(Borrowings) OVER (ORDER BY MonthStart)           AS PreviousMonth,
       Borrowings - LAG(Borrowings) OVER (ORDER BY MonthStart) AS Change
FROM   Monthly
ORDER BY MonthStart DESC;""",
    },
    {
        "id": "window", "group": CONCEPTS, "concept": "Window functions",
        "title": "Top 3 books inside every category (ROW_NUMBER, RANK, DENSE_RANK)",
        "what": "Each function numbers books within their category (PARTITION BY) by borrow count. They differ only on ties.",
        "why": "Window functions rank or total rows WITHOUT collapsing them like GROUP BY — perfect for 'top N per group'.",
        "sql": """WITH BookCounts AS (
    SELECT c.CategoryName, b.Title, COUNT(*) AS Borrowings
    FROM   dbo.BookTransactions AS t
    INNER JOIN dbo.Books      AS b ON b.BookID     = t.BookID
    INNER JOIN dbo.Categories AS c ON c.CategoryID = b.CategoryID
    GROUP BY c.CategoryName, b.Title
),
Ranked AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY CategoryName ORDER BY Borrowings DESC, Title) AS RowNum,
           RANK()       OVER (PARTITION BY CategoryName ORDER BY Borrowings DESC)        AS RankNo,
           DENSE_RANK() OVER (PARTITION BY CategoryName ORDER BY Borrowings DESC)        AS DenseRankNo
    FROM BookCounts
)
SELECT CategoryName, RowNum, RankNo, DenseRankNo, Title, Borrowings
FROM   Ranked
WHERE  RowNum <= 3
ORDER BY CategoryName, RowNum;""",
    },
    {
        "id": "view", "group": CONCEPTS, "concept": "Views",
        "title": "Reading summary view (favourite category per member)",
        "what": "Queries dbo.vw_MemberReadingSummary — a saved query that combines age, totals and favourite category for every member.",
        "why": "Views hide complex joins behind a simple name, keep logic in one place and can limit which columns (e.g. no email) a report sees.",
        "definition_of": "dbo.vw_MemberReadingSummary",
        "sql": """SELECT TOP (15)
       FullName,
       AgeGroup,
       TotalBorrowed,
       CurrentlyIssued,
       FavouriteCategory
FROM   dbo.vw_MemberReadingSummary
ORDER BY TotalBorrowed DESC;""",
    },
    {
        "id": "procedure", "group": CONCEPTS, "concept": "Stored procedures",
        "title": "Favourite category per age group (procedure with optional filters)",
        "what": "Executes dbo.usp_ReadingPreferencesByAgeGroup. It accepts optional @FromDate, @ToDate and @CategoryID parameters.",
        "why": "Procedures store business logic on the server, are pre-compiled, and are called by the dashboard with parameters (safe from SQL injection). "
               "usp_IssueBook and usp_ReturnBook enforce the library's lending rules the same way.",
        "definition_of": "dbo.usp_ReadingPreferencesByAgeGroup",
        "sql": """EXEC dbo.usp_ReadingPreferencesByAgeGroup
     @FromDate   = NULL,   -- e.g. '2026-01-01'
     @ToDate     = NULL,
     @CategoryID = NULL;""",
    },

    # ======================================================================
    # PART 2 — BUSINESS QUESTIONS (brief section 7, A–J)
    # vw_BorrowingDetails contains RETURNED and ISSUED loans, so history is complete.
    # AgeGroup there is the reader's age AT THE TIME OF BORROWING.
    # ======================================================================
    {
        "id": "q-a", "group": QUESTIONS, "concept": "A",
        "title": "Most popular category in each age group",
        "what": "Counts loans per age group and category, then keeps the category whose count equals the maximum for its group (a correlated subquery).",
        "why": "Answers 'what does each generation read?' Ties are all kept, so no category is hidden unfairly.",
        "sql": """WITH Counts AS (
    SELECT AgeGroup, AgeGroupOrder, CategoryName, COUNT(*) AS Borrowings
    FROM   dbo.vw_BorrowingDetails
    GROUP BY AgeGroup, AgeGroupOrder, CategoryName
)
SELECT c.AgeGroup, c.CategoryName AS MostPopularCategory, c.Borrowings
FROM   Counts AS c
WHERE  c.Borrowings = (SELECT MAX(c2.Borrowings)
                       FROM   Counts AS c2
                       WHERE  c2.AgeGroup = c.AgeGroup)
ORDER BY c.AgeGroupOrder;""",
    },
    {
        "id": "q-b", "group": QUESTIONS, "concept": "B",
        "title": "Most borrowed genres among readers aged 18–25",
        "what": "Filters loans made by 18–25 year-olds, groups by category and shows each category's share of that age group's reading.",
        "why": "The core target audience question from the brief. A windowed SUM gives the percentage without a second query.",
        "sql": """SELECT TOP (5)
       CategoryName,
       COUNT(*) AS Borrowings,
       CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,1)) AS SharePct
FROM   dbo.vw_BorrowingDetails
WHERE  AgeGroup = '18-25'
GROUP BY CategoryName
ORDER BY Borrowings DESC;""",
    },
    {
        "id": "q-c", "group": QUESTIONS, "concept": "C",
        "title": "Age group with the highest number of borrowings",
        "what": "Totals loans per age group, plus distinct readers and loans per reader so a large group is not mistaken for a keen one.",
        "why": "Raw totals favour big groups; 'per reader' shows intensity. Presenting both avoids a misleading conclusion.",
        "sql": """SELECT AgeGroup,
       COUNT(*)                                                    AS Borrowings,
       COUNT(DISTINCT MemberID)                                    AS Readers,
       CAST(1.0 * COUNT(*) / COUNT(DISTINCT MemberID) AS DECIMAL(5,1)) AS BorrowingsPerReader
FROM   dbo.vw_BorrowingDetails
GROUP BY AgeGroup, AgeGroupOrder
ORDER BY Borrowings DESC;""",
    },
    {
        "id": "q-d", "group": QUESTIONS, "concept": "D",
        "title": "Top 5 most borrowed books",
        "what": "Counts loans per book; WITH TIES also returns any book tied with 5th place.",
        "why": "Drives purchasing decisions — popular titles may need extra copies.",
        "sql": """SELECT TOP (5) WITH TIES
       b.Title,
       b.Author,
       c.CategoryName,
       COUNT(*)                   AS Borrowings,
       COUNT(DISTINCT t.MemberID) AS UniqueReaders
FROM   dbo.BookTransactions AS t
INNER JOIN dbo.Books      AS b ON b.BookID     = t.BookID
INNER JOIN dbo.Categories AS c ON c.CategoryID = b.CategoryID
GROUP BY b.BookID, b.Title, b.Author, c.CategoryName
ORDER BY Borrowings DESC;""",
    },
    {
        "id": "q-e", "group": QUESTIONS, "concept": "E",
        "title": "Members who borrowed more than five books",
        "what": "Groups loans by member and keeps members with more than five (HAVING). Includes their number of distinct categories.",
        "why": "Identifies the library's most engaged readers, e.g. for a loyalty programme.",
        "sql": """SELECT m.MemberID,
       m.FullName,
       COUNT(*)                     AS BooksBorrowed,
       COUNT(DISTINCT b.CategoryID) AS CategoriesRead
FROM   dbo.BookTransactions AS t
INNER JOIN dbo.Members AS m ON m.MemberID = t.MemberID
INNER JOIN dbo.Books   AS b ON b.BookID   = t.BookID
GROUP BY m.MemberID, m.FullName
HAVING COUNT(*) > 5
ORDER BY BooksBorrowed DESC, m.FullName;""",
    },
    {
        "id": "q-f", "group": QUESTIONS, "concept": "F",
        "title": "Categories with the most unique readers",
        "what": "COUNT(DISTINCT MemberID) per category — how many different people read it, not how many loans.",
        "why": "A category with many loans from a few fans is different from one with broad appeal. This shows reach.",
        "sql": """SELECT c.CategoryName,
       COUNT(DISTINCT t.MemberID) AS UniqueReaders,
       COUNT(t.TransactionID)     AS Borrowings
FROM   dbo.Categories AS c
LEFT  JOIN dbo.Books            AS b ON b.CategoryID = c.CategoryID
LEFT  JOIN dbo.BookTransactions AS t ON t.BookID     = b.BookID
GROUP BY c.CategoryName
ORDER BY UniqueReaders DESC;""",
    },
    {
        "id": "q-g", "group": QUESTIONS, "concept": "G",
        "title": "Monthly borrowing trends (last 12 months)",
        "what": "Buckets loans by calendar month for the last 12 months showing loans, distinct readers and how many categories were read.",
        "why": "Shows seasonality (exam months, holidays) and whether usage is growing.",
        "sql": """SELECT FORMAT(IssueMonth, 'yyyy-MM')  AS [Month],
       COUNT(*)                       AS Borrowings,
       COUNT(DISTINCT MemberID)       AS Readers,
       COUNT(DISTINCT CategoryID)     AS CategoriesRead
FROM   dbo.vw_BorrowingDetails
WHERE  IssueMonth >= DATEADD(MONTH, -11, DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1))
GROUP BY IssueMonth
ORDER BY IssueMonth;""",
    },
    {
        "id": "q-h", "group": QUESTIONS, "concept": "H",
        "title": "Members who have never borrowed a book",
        "what": "LEFT JOIN members to loans and keep rows where no loan matched (TransactionID IS NULL).",
        "why": "These members signed up but never engaged — candidates for a welcome or reminder campaign.",
        "sql": """SELECT m.MemberID,
       m.FullName,
       m.JoinedDate,
       m.MemberStatus,
       DATEDIFF(DAY, m.JoinedDate, CAST(GETDATE() AS DATE)) AS DaysSinceJoining
FROM   dbo.Members AS m
LEFT  JOIN dbo.BookTransactions AS t ON t.MemberID = m.MemberID
WHERE  t.TransactionID IS NULL
ORDER BY m.JoinedDate;""",
    },
    {
        "id": "q-i", "group": QUESTIONS, "concept": "I",
        "title": "Books that have never been borrowed",
        "what": "NOT EXISTS keeps books for which no transaction exists — an alternative to the LEFT JOIN … IS NULL pattern.",
        "why": "Unused stock: promote it, move it, or stop buying similar titles.",
        "sql": """SELECT b.BookID,
       b.Title,
       b.Author,
       c.CategoryName,
       b.TotalCopies
FROM   dbo.Books AS b
INNER JOIN dbo.Categories AS c ON c.CategoryID = b.CategoryID
WHERE  NOT EXISTS (SELECT 1
                   FROM   dbo.BookTransactions AS t
                   WHERE  t.BookID = b.BookID)
ORDER BY c.CategoryName, b.Title;""",
    },
    {
        "id": "q-j", "group": QUESTIONS, "concept": "J",
        "title": "Most popular category per age group using ROW_NUMBER and RANK",
        "what": "Ranks categories inside each age group. ROW_NUMBER always picks exactly one winner; RANK shows if there was a tie.",
        "why": "The window-function version of question A — shorter and the standard pattern for 'top 1 per group'.",
        "sql": """WITH Counts AS (
    SELECT AgeGroup, AgeGroupOrder, CategoryName, COUNT(*) AS Borrowings
    FROM   dbo.vw_BorrowingDetails
    GROUP BY AgeGroup, AgeGroupOrder, CategoryName
),
Ranked AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY AgeGroup ORDER BY Borrowings DESC, CategoryName) AS RowNum,
           RANK()       OVER (PARTITION BY AgeGroup ORDER BY Borrowings DESC)               AS RankNo,
           SUM(Borrowings) OVER (PARTITION BY AgeGroup)                                     AS GroupTotal
    FROM Counts
)
SELECT AgeGroup,
       CategoryName AS TopCategory,
       Borrowings,
       CAST(100.0 * Borrowings / GroupTotal AS DECIMAL(5,1)) AS SharePct,
       RankNo
FROM   Ranked
WHERE  RowNum = 1
ORDER BY AgeGroupOrder;""",
    },
]

BY_ID = {q["id"]: q for q in QUERIES}


def catalogue():
    return [{k: v for k, v in q.items()} for q in QUERIES]


def run_catalogue_query(query_id):
    q = BY_ID.get(query_id)
    if not q:
        raise DatabaseError("Unknown query.", 404)
    result = query_with_columns(q["sql"])
    if q.get("definition_of"):
        d = query_one("SELECT OBJECT_DEFINITION(OBJECT_ID(?)) AS Definition", (q["definition_of"],))
        result["definition"] = d["Definition"] if d else None
    return result


# ---------------------------------------------------------------------------
# Read-only console
# ---------------------------------------------------------------------------
FORBIDDEN = re.compile(
    r"\b(INSERT|UPDATE|DELETE|MERGE|DROP|ALTER|CREATE|TRUNCATE|EXEC|EXECUTE|GRANT|REVOKE|DENY|"
    r"BACKUP|RESTORE|SHUTDOWN|DBCC|INTO|OPENROWSET|OPENQUERY|OPENDATASOURCE|BULK|WAITFOR|USE|KILL|"
    r"SP_\w+|XP_\w+)\b", re.IGNORECASE)


def strip_comments(sql):
    sql = re.sub(r"/\*.*?\*/", " ", sql, flags=re.S)
    sql = re.sub(r"--[^\n]*", " ", sql)
    return sql


def run_console(sql):
    """Run a user-typed query safely:
       * must be a single SELECT (or WITH … SELECT) statement
       * no data-changing keywords
       * executed inside a transaction that is ALWAYS rolled back
       * max 500 rows, 15 second timeout
    """
    if not sql or not sql.strip():
        raise DatabaseError("Type a SELECT query first.")
    if len(sql) > 8000:
        raise DatabaseError("Query is too long.")
    code = strip_comments(sql)
    # remove string literals before checking keywords, so 'Delete' inside text is allowed
    code_no_strings = re.sub(r"N?'(?:[^']|'')*'", "''", code)
    body = code_no_strings.strip().rstrip(";").strip()
    if ";" in body:
        raise DatabaseError("Only one statement at a time, please.")
    if not re.match(r"^(SELECT|WITH)\b", body, re.IGNORECASE):
        raise DatabaseError("The console is read-only: queries must start with SELECT or WITH.")
    bad = FORBIDDEN.search(body)
    if bad:
        raise DatabaseError(f"'{bad.group(0).upper()}' is not allowed in the read-only console.")
    return query_with_columns(sql, read_only=True, max_rows=500)
