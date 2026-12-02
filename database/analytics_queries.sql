/* =====================================================================
   LIBRORA — Analytics query library
   File   : database/analytics_queries.sql
   Source : generated from backend/queries/sql_explorer.py
            (run `python backend/export_queries.py` after editing it)

   Open in SSMS, highlight one query and press F5 to run just that query.
   Every query here is also shown and executed live on the
   SQL Explorer page of the dashboard.
   ===================================================================== */

USE LibraryManagement;
GO


/* ##################################################################
   SQL CONCEPTS
   ################################################################## */

-- ----------------------------------------------------------------------
-- 01. SELECT & WHERE — Active members who joined in the last 6 months
--     WHAT: Reads chosen columns from Members and keeps only rows that match
--     two conditions joined with AND.
--     WHY : Filtering at the database is the basis of every report: the
--     server sends back only the rows we need. Email is deliberately not
--     selected because this list does not need it.
-- ----------------------------------------------------------------------
SELECT MemberID,
       FullName,
       JoinedDate,
       MemberStatus
FROM   dbo.Members
WHERE  MemberStatus = 'Active'
  AND  JoinedDate  >= DATEADD(MONTH, -6, CAST(GETDATE() AS DATE))
ORDER BY JoinedDate DESC;
GO

-- ----------------------------------------------------------------------
-- 02. ORDER BY — Newest books first, then alphabetical
--     WHAT: Sorts books by PublishedYear (newest first) and breaks ties by
--     Title A–Z. TOP limits the output to 15 rows.
--     WHY : Multi-column sorting gives a stable, predictable order — used
--     for 'new arrivals' lists.
-- ----------------------------------------------------------------------
SELECT TOP (15)
       Title,
       Author,
       PublishedYear,
       TotalCopies
FROM   dbo.Books
ORDER BY PublishedYear DESC,   -- newest first
         Title         ASC;    -- tie-breaker
GO

-- ----------------------------------------------------------------------
-- 03. GROUP BY & HAVING — Titles and copies per category (categories with 7+ titles)
--     WHAT: Collapses books into one row per category, counts titles and
--     sums copies. HAVING filters the groups after aggregation.
--     WHY : WHERE filters rows before grouping, HAVING filters groups after
--     grouping — a key difference examiners like to ask about.
-- ----------------------------------------------------------------------
SELECT c.CategoryName,
       COUNT(b.BookID)    AS Titles,
       SUM(b.TotalCopies) AS Copies
FROM   dbo.Categories AS c
INNER JOIN dbo.Books  AS b ON b.CategoryID = c.CategoryID
GROUP BY c.CategoryName
HAVING COUNT(b.BookID) >= 7
ORDER BY Copies DESC;
GO

-- ----------------------------------------------------------------------
-- 04. COUNT & SUM — Library-wide borrowing totals
--     WHAT: COUNT(*) counts all loans, SUM(CASE …) counts loans in a given
--     state, COUNT(DISTINCT …) counts unique members and titles.
--     WHY : Conditional aggregation (SUM + CASE) produces several KPIs in
--     one table scan instead of several queries.
-- ----------------------------------------------------------------------
SELECT COUNT(*)                                                       AS TotalBorrowings,
       SUM(CASE WHEN TransactionStatus = 'Returned' THEN 1 ELSE 0 END) AS Returned,
       SUM(CASE WHEN TransactionStatus = 'Issued'   THEN 1 ELSE 0 END) AS OnLoanNow,
       COUNT(DISTINCT MemberID)                                       AS UniqueReaders,
       COUNT(DISTINCT BookID)                                         AS UniqueTitlesBorrowed
FROM   dbo.BookTransactions;
GO

-- ----------------------------------------------------------------------
-- 05. INNER JOIN — Latest 15 borrowings with book, category and member
--     WHAT: Joins four tables on their keys so each loan shows the book
--     title, its category and the member's name.
--     WHY : Data is stored once per table (normalised); joins put it back
--     together for display. INNER JOIN keeps only matching rows.
-- ----------------------------------------------------------------------
SELECT TOP (15)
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
ORDER BY t.IssueDate DESC, t.TransactionID DESC;
GO

-- ----------------------------------------------------------------------
-- 06. LEFT JOIN — Least borrowed books (including never borrowed)
--     WHAT: Keeps EVERY book from the left table; books with no loans get
--     NULLs from the right side, which COUNT turns into 0.
--     WHY : An INNER JOIN would silently drop unpopular books. LEFT JOIN is
--     how we find gaps in the collection.
-- ----------------------------------------------------------------------
SELECT TOP (15)
       b.Title,
       c.CategoryName,
       COUNT(t.TransactionID) AS TimesBorrowed   -- COUNT(column) ignores NULLs
FROM   dbo.Books AS b
INNER JOIN dbo.Categories      AS c ON c.CategoryID = b.CategoryID
LEFT  JOIN dbo.BookTransactions AS t ON t.BookID    = b.BookID
GROUP BY b.Title, c.CategoryName
ORDER BY TimesBorrowed ASC, b.Title;
GO

-- ----------------------------------------------------------------------
-- 07. DATEDIFF — Average days kept and late returns per category
--     WHAT: DATEDIFF(DAY, IssueDate, ReturnDate) measures how long each
--     returned book was kept; comparing ReturnDate with DueDate finds late
--     returns.
--     WHY : Date arithmetic powers overdue tracking and shows which
--     categories are read slowly (long books) or returned late.
-- ----------------------------------------------------------------------
SELECT c.CategoryName,
       CAST(AVG(1.0 * DATEDIFF(DAY, t.IssueDate, t.ReturnDate)) AS DECIMAL(6,1)) AS AvgDaysKept,
       SUM(CASE WHEN t.ReturnDate > t.DueDate THEN 1 ELSE 0 END)           AS LateReturns,
       COUNT(*)                                                            AS ReturnedLoans
FROM   dbo.BookTransactions AS t
INNER JOIN dbo.Books      AS b ON b.BookID     = t.BookID
INNER JOIN dbo.Categories AS c ON c.CategoryID = b.CategoryID
WHERE  t.TransactionStatus = 'Returned'
GROUP BY c.CategoryName
ORDER BY AvgDaysKept DESC;
GO

-- ----------------------------------------------------------------------
-- 08. CASE — Members per age group (age calculated from date of birth)
--     WHAT: Calculates each member's exact age from DateOfBirth, then a CASE
--     expression maps the age to a group label and a sort key.
--     WHY : Age is never stored (it changes every year). DATEDIFF(YEAR) only
--     counts year boundaries, so we subtract 1 if this year's birthday
--     hasn't happened yet.
-- ----------------------------------------------------------------------
SELECT AgeGroup, COUNT(*) AS Members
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
ORDER BY SortKey;
GO

-- ----------------------------------------------------------------------
-- 09. Subquery — Members who borrow more than the average member
--     WHAT: The inner query computes the average number of loans per member;
--     HAVING compares each member's count against it.
--     WHY : Subqueries let one query use the result of another — here a
--     dynamic threshold instead of a hard-coded number.
-- ----------------------------------------------------------------------
SELECT m.MemberID,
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
ORDER BY Borrowings DESC;
GO

-- ----------------------------------------------------------------------
-- 10. Common Table Expression — Month-over-month change in borrowings
--     WHAT: The CTE 'Monthly' first totals loans per month; the outer query
--     reads it like a table and uses LAG to fetch the previous month.
--     WHY : CTEs split a complex query into named, readable steps — far
--     easier to explain and debug than nested subqueries.
-- ----------------------------------------------------------------------
WITH Monthly AS (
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
ORDER BY MonthStart DESC;
GO

-- ----------------------------------------------------------------------
-- 11. Window functions — Top 3 books inside every category (ROW_NUMBER, RANK, DENSE_RANK)
--     WHAT: Each function numbers books within their category (PARTITION BY)
--     by borrow count. They differ only on ties.
--     WHY : Window functions rank or total rows WITHOUT collapsing them like
--     GROUP BY — perfect for 'top N per group'.
-- ----------------------------------------------------------------------
WITH BookCounts AS (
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
ORDER BY CategoryName, RowNum;
GO

-- ----------------------------------------------------------------------
-- 12. Views — Reading summary view (favourite category per member)
--     WHAT: Queries dbo.vw_MemberReadingSummary — a saved query that
--     combines age, totals and favourite category for every member.
--     WHY : Views hide complex joins behind a simple name, keep logic in one
--     place and can limit which columns (e.g. no email) a report sees.
-- ----------------------------------------------------------------------
SELECT TOP (15)
       FullName,
       AgeGroup,
       TotalBorrowed,
       CurrentlyIssued,
       FavouriteCategory
FROM   dbo.vw_MemberReadingSummary
ORDER BY TotalBorrowed DESC;
GO

-- ----------------------------------------------------------------------
-- 13. Stored procedures — Favourite category per age group (procedure with optional filters)
--     WHAT: Executes dbo.usp_ReadingPreferencesByAgeGroup. It accepts
--     optional @FromDate, @ToDate and @CategoryID parameters.
--     WHY : Procedures store business logic on the server, are pre-compiled,
--     and are called by the dashboard with parameters (safe from SQL
--     injection). usp_IssueBook and usp_ReturnBook enforce the library's
--     lending rules the same way.
-- ----------------------------------------------------------------------
EXEC dbo.usp_ReadingPreferencesByAgeGroup
     @FromDate   = NULL,   -- e.g. '2026-01-01'
     @ToDate     = NULL,
     @CategoryID = NULL;
GO


/* ##################################################################
   BUSINESS QUESTIONS
   ################################################################## */

-- ----------------------------------------------------------------------
-- 14. Question A — Most popular category in each age group
--     WHAT: Counts loans per age group and category, then keeps the category
--     whose count equals the maximum for its group (a correlated subquery).
--     WHY : Answers 'what does each generation read?' Ties are all kept, so
--     no category is hidden unfairly.
-- ----------------------------------------------------------------------
WITH Counts AS (
    SELECT AgeGroup, AgeGroupOrder, CategoryName, COUNT(*) AS Borrowings
    FROM   dbo.vw_BorrowingDetails
    GROUP BY AgeGroup, AgeGroupOrder, CategoryName
)
SELECT c.AgeGroup, c.CategoryName AS MostPopularCategory, c.Borrowings
FROM   Counts AS c
WHERE  c.Borrowings = (SELECT MAX(c2.Borrowings)
                       FROM   Counts AS c2
                       WHERE  c2.AgeGroup = c.AgeGroup)
ORDER BY c.AgeGroupOrder;
GO

-- ----------------------------------------------------------------------
-- 15. Question B — Most borrowed genres among readers aged 18–25
--     WHAT: Filters loans made by 18–25 year-olds, groups by category and
--     shows each category's share of that age group's reading.
--     WHY : The core target audience question from the brief. A windowed SUM
--     gives the percentage without a second query.
-- ----------------------------------------------------------------------
SELECT TOP (5)
       CategoryName,
       COUNT(*) AS Borrowings,
       CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,1)) AS SharePct
FROM   dbo.vw_BorrowingDetails
WHERE  AgeGroup = '18-25'
GROUP BY CategoryName
ORDER BY Borrowings DESC;
GO

-- ----------------------------------------------------------------------
-- 16. Question C — Age group with the highest number of borrowings
--     WHAT: Totals loans per age group, plus distinct readers and loans per
--     reader so a large group is not mistaken for a keen one.
--     WHY : Raw totals favour big groups; 'per reader' shows intensity.
--     Presenting both avoids a misleading conclusion.
-- ----------------------------------------------------------------------
SELECT AgeGroup,
       COUNT(*)                                                    AS Borrowings,
       COUNT(DISTINCT MemberID)                                    AS Readers,
       CAST(1.0 * COUNT(*) / COUNT(DISTINCT MemberID) AS DECIMAL(5,1)) AS BorrowingsPerReader
FROM   dbo.vw_BorrowingDetails
GROUP BY AgeGroup, AgeGroupOrder
ORDER BY Borrowings DESC;
GO

-- ----------------------------------------------------------------------
-- 17. Question D — Top 5 most borrowed books
--     WHAT: Counts loans per book; WITH TIES also returns any book tied with
--     5th place.
--     WHY : Drives purchasing decisions — popular titles may need extra
--     copies.
-- ----------------------------------------------------------------------
SELECT TOP (5) WITH TIES
       b.Title,
       b.Author,
       c.CategoryName,
       COUNT(*)                   AS Borrowings,
       COUNT(DISTINCT t.MemberID) AS UniqueReaders
FROM   dbo.BookTransactions AS t
INNER JOIN dbo.Books      AS b ON b.BookID     = t.BookID
INNER JOIN dbo.Categories AS c ON c.CategoryID = b.CategoryID
GROUP BY b.BookID, b.Title, b.Author, c.CategoryName
ORDER BY Borrowings DESC;
GO

-- ----------------------------------------------------------------------
-- 18. Question E — Members who borrowed more than five books
--     WHAT: Groups loans by member and keeps members with more than five
--     (HAVING). Includes their number of distinct categories.
--     WHY : Identifies the library's most engaged readers, e.g. for a
--     loyalty programme.
-- ----------------------------------------------------------------------
SELECT m.MemberID,
       m.FullName,
       COUNT(*)                     AS BooksBorrowed,
       COUNT(DISTINCT b.CategoryID) AS CategoriesRead
FROM   dbo.BookTransactions AS t
INNER JOIN dbo.Members AS m ON m.MemberID = t.MemberID
INNER JOIN dbo.Books   AS b ON b.BookID   = t.BookID
GROUP BY m.MemberID, m.FullName
HAVING COUNT(*) > 5
ORDER BY BooksBorrowed DESC, m.FullName;
GO

-- ----------------------------------------------------------------------
-- 19. Question F — Categories with the most unique readers
--     WHAT: COUNT(DISTINCT MemberID) per category — how many different
--     people read it, not how many loans.
--     WHY : A category with many loans from a few fans is different from one
--     with broad appeal. This shows reach.
-- ----------------------------------------------------------------------
SELECT c.CategoryName,
       COUNT(DISTINCT t.MemberID) AS UniqueReaders,
       COUNT(t.TransactionID)     AS Borrowings
FROM   dbo.Categories AS c
LEFT  JOIN dbo.Books            AS b ON b.CategoryID = c.CategoryID
LEFT  JOIN dbo.BookTransactions AS t ON t.BookID     = b.BookID
GROUP BY c.CategoryName
ORDER BY UniqueReaders DESC;
GO

-- ----------------------------------------------------------------------
-- 20. Question G — Monthly borrowing trends (last 12 months)
--     WHAT: Buckets loans by calendar month for the last 12 months showing
--     loans, distinct readers and how many categories were read.
--     WHY : Shows seasonality (exam months, holidays) and whether usage is
--     growing.
-- ----------------------------------------------------------------------
SELECT FORMAT(IssueMonth, 'yyyy-MM')  AS [Month],
       COUNT(*)                       AS Borrowings,
       COUNT(DISTINCT MemberID)       AS Readers,
       COUNT(DISTINCT CategoryID)     AS CategoriesRead
FROM   dbo.vw_BorrowingDetails
WHERE  IssueMonth >= DATEADD(MONTH, -11, DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1))
GROUP BY IssueMonth
ORDER BY IssueMonth;
GO

-- ----------------------------------------------------------------------
-- 21. Question H — Members who have never borrowed a book
--     WHAT: LEFT JOIN members to loans and keep rows where no loan matched
--     (TransactionID IS NULL).
--     WHY : These members signed up but never engaged — candidates for a
--     welcome or reminder campaign.
-- ----------------------------------------------------------------------
SELECT m.MemberID,
       m.FullName,
       m.JoinedDate,
       m.MemberStatus,
       DATEDIFF(DAY, m.JoinedDate, CAST(GETDATE() AS DATE)) AS DaysSinceJoining
FROM   dbo.Members AS m
LEFT  JOIN dbo.BookTransactions AS t ON t.MemberID = m.MemberID
WHERE  t.TransactionID IS NULL
ORDER BY m.JoinedDate;
GO

-- ----------------------------------------------------------------------
-- 22. Question I — Books that have never been borrowed
--     WHAT: NOT EXISTS keeps books for which no transaction exists — an
--     alternative to the LEFT JOIN … IS NULL pattern.
--     WHY : Unused stock: promote it, move it, or stop buying similar
--     titles.
-- ----------------------------------------------------------------------
SELECT b.BookID,
       b.Title,
       b.Author,
       c.CategoryName,
       b.TotalCopies
FROM   dbo.Books AS b
INNER JOIN dbo.Categories AS c ON c.CategoryID = b.CategoryID
WHERE  NOT EXISTS (SELECT 1
                   FROM   dbo.BookTransactions AS t
                   WHERE  t.BookID = b.BookID)
ORDER BY c.CategoryName, b.Title;
GO

-- ----------------------------------------------------------------------
-- 23. Question J — Most popular category per age group using ROW_NUMBER and RANK
--     WHAT: Ranks categories inside each age group. ROW_NUMBER always picks
--     exactly one winner; RANK shows if there was a tie.
--     WHY : The window-function version of question A — shorter and the
--     standard pattern for 'top 1 per group'.
-- ----------------------------------------------------------------------
WITH Counts AS (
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
ORDER BY AgeGroupOrder;
GO
