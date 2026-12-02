/* =====================================================================
   LIBRORA — PRESENTATION DEMO SCRIPT (SSMS)
   Highlight one block and press F5 to run only that block.
   ===================================================================== */
USE LibraryManagement;
GO

/* ---------------------------------------------------------------------
   STEP 1 — What is in the database?  (tables, views, procedures)
   --------------------------------------------------------------------- */
SELECT  o.type_desc AS ObjectType, s.name + '.' + o.name AS ObjectName
FROM    sys.objects o JOIN sys.schemas s ON s.schema_id = o.schema_id
WHERE   o.type IN ('U','V','P','IF') AND o.is_ms_shipped = 0
ORDER BY o.type_desc, o.name;

-- Row counts per table
SELECT 'Members' AS TableName, COUNT(*) AS Rows FROM dbo.Members
UNION ALL SELECT 'Categories', COUNT(*) FROM dbo.Categories
UNION ALL SELECT 'Books', COUNT(*) FROM dbo.Books
UNION ALL SELECT 'BookTransactions', COUNT(*) FROM dbo.BookTransactions;
GO

/* ---------------------------------------------------------------------
   STEP 2 — Look at the raw data in each table
   --------------------------------------------------------------------- */
SELECT TOP (10) * FROM dbo.Members ORDER BY MemberID;
SELECT * FROM dbo.Categories;
SELECT TOP (10) * FROM dbo.Books ORDER BY BookID;
SELECT TOP (10) * FROM dbo.BookTransactions ORDER BY TransactionID DESC;
GO

/* ---------------------------------------------------------------------
   STEP 3 — Age is CALCULATED from DateOfBirth (never stored)
   --------------------------------------------------------------------- */
SELECT TOP (10) MemberID, FullName, DateOfBirth, Age, AgeGroup
FROM dbo.vw_MemberProfile ORDER BY MemberID;
GO

/* ---------------------------------------------------------------------
   STEP 4 — The key business questions
   --------------------------------------------------------------------- */
-- Which age group borrows the most?
SELECT AgeGroup, COUNT(*) AS Borrowings, COUNT(DISTINCT MemberID) AS Readers
FROM dbo.vw_BorrowingDetails
GROUP BY AgeGroup, AgeGroupOrder
ORDER BY Borrowings DESC;

-- Favourite category of every age group (window function)
WITH Counts AS (
    SELECT AgeGroup, AgeGroupOrder, CategoryName, COUNT(*) AS Borrowings
    FROM dbo.vw_BorrowingDetails
    GROUP BY AgeGroup, AgeGroupOrder, CategoryName
)
SELECT AgeGroup, CategoryName AS FavouriteCategory, Borrowings
FROM (SELECT *, ROW_NUMBER() OVER (PARTITION BY AgeGroup ORDER BY Borrowings DESC) AS rn FROM Counts) r
WHERE rn = 1
ORDER BY AgeGroupOrder;

-- Same answer from the stored procedure the dashboard uses
EXEC dbo.usp_ReadingPreferencesByAgeGroup;
GO

/* ---------------------------------------------------------------------
   STEP 5 — LIVE SYNC PROOF
   Run this, then issue / return / add / edit / delete something in the
   dashboard, then run it again: the new rows appear here instantly.
   --------------------------------------------------------------------- */
-- Latest 5 borrowings (a book you just issued appears at the top)
SELECT TOP (5) t.TransactionID, t.IssueDate, t.DueDate, t.ReturnDate, t.TransactionStatus,
       b.Title, m.FullName AS Member
FROM dbo.BookTransactions t
JOIN dbo.Books   b ON b.BookID   = t.BookID
JOIN dbo.Members m ON m.MemberID = t.MemberID
ORDER BY t.TransactionID DESC;

-- Newest members (a member you just added appears at the top)
SELECT TOP (5) MemberID, FullName, Email, DateOfBirth, JoinedDate, MemberStatus
FROM dbo.Members ORDER BY MemberID DESC;

-- Newest books (a book you just added / edited appears at the top)
SELECT TOP (5) BookID, Title, Author, ISBN, TotalCopies FROM dbo.Books ORDER BY BookID DESC;

-- Dashboard KPI numbers — compare with the Overview cards
EXEC dbo.usp_DashboardSummary;
GO

/* ---------------------------------------------------------------------
   STEP 6 — The other direction: change data HERE, refresh the dashboard
   (uncomment, run, then press Refresh in the dashboard)
   --------------------------------------------------------------------- */
-- EXEC dbo.usp_IssueBook @BookID = 9, @MemberID = 1;      -- Clean Code to member 1
-- UPDATE dbo.Books SET TotalCopies = TotalCopies + 1 WHERE BookID = 9;
GO

/* ---------------------------------------------------------------------
   STEP 7 — Library rules live in SQL Server (this should FAIL on purpose)
   --------------------------------------------------------------------- */
-- A member with overdue books cannot borrow:
-- DECLARE @m INT = (SELECT TOP 1 MemberID FROM dbo.vw_BorrowingDetails WHERE EffectiveStatus = 'Overdue');
-- EXEC dbo.usp_IssueBook @BookID = 78, @MemberID = @m;
GO
