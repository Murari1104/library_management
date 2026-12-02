/* =====================================================================
   LIBRORA — Library User Behaviour & Reading Intelligence
   File    : database/schema.sql
   Target  : Microsoft SQL Server 2016 or newer (Express / Developer / Standard)
   Purpose : Creates the LibraryManagement database from scratch:
               1. Database
               2. Tables + constraints + indexes
               3. Age-group function (age is CALCULATED, never stored)
               4. Views used by the dashboard
               5. Stored procedures (issue / return / profile / analytics)
               6. SYNTHETIC SAMPLE DATA (clearly labelled, safe to delete)

   HOW TO RUN
     Option A (SSMS) : open this file -> press F5 (Execute).
     Option B (app)  : python backend/init_db.py --reset

   WARNING: this script DROPS and re-creates the LibraryManagement
            database. Run it only for a fresh install / demo reset.
   ===================================================================== */

USE master;
GO

IF DB_ID(N'LibraryManagement') IS NOT NULL
BEGIN
    -- Kick out open connections (SSMS tabs, the Flask app) so the drop succeeds
    ALTER DATABASE LibraryManagement SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE LibraryManagement;
END
GO

CREATE DATABASE LibraryManagement;
GO

USE LibraryManagement;
GO

SET NOCOUNT ON;
GO

/* =====================================================================
   1. TABLES
   ===================================================================== */

/* ---------------------------------------------------------------------
   Members — people registered with the library.
   Age is NOT stored: it is calculated from DateOfBirth by dbo.fn_AgeGroup,
   so it is always correct on any day the query runs.
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Members
(
    MemberID      INT            IDENTITY(1,1) NOT NULL,
    FullName      NVARCHAR(120)  NOT NULL,
    Email         NVARCHAR(254)  NOT NULL,
    DateOfBirth   DATE           NOT NULL,
    Phone         VARCHAR(20)    NULL,
    JoinedDate    DATE           NOT NULL CONSTRAINT DF_Members_JoinedDate   DEFAULT (CAST(GETDATE() AS DATE)),
    MemberStatus  VARCHAR(10)    NOT NULL CONSTRAINT DF_Members_MemberStatus DEFAULT ('Active'),
    CreatedAt     DATETIME2(0)   NOT NULL CONSTRAINT DF_Members_CreatedAt    DEFAULT (SYSDATETIME()),

    CONSTRAINT PK_Members          PRIMARY KEY CLUSTERED (MemberID),
    CONSTRAINT UQ_Members_Email    UNIQUE (Email),
    CONSTRAINT CK_Members_Status   CHECK (MemberStatus IN ('Active', 'Inactive', 'Suspended')),
    CONSTRAINT CK_Members_Email    CHECK (Email LIKE '%_@_%._%'),
    CONSTRAINT CK_Members_DOB      CHECK (DateOfBirth >= '1900-01-01' AND DateOfBirth <= JoinedDate)
);
GO

/* ---------------------------------------------------------------------
   Categories — book genres (Education, Technology, ...)
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Categories
(
    CategoryID    INT            IDENTITY(1,1) NOT NULL,
    CategoryName  NVARCHAR(60)   NOT NULL,
    Description   NVARCHAR(300)  NULL,

    CONSTRAINT PK_Categories       PRIMARY KEY CLUSTERED (CategoryID),
    CONSTRAINT UQ_Categories_Name  UNIQUE (CategoryName)
);
GO

/* ---------------------------------------------------------------------
   Books — one row per TITLE. TotalCopies = physical copies owned.
   Available copies are calculated (TotalCopies - currently issued).
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Books
(
    BookID         INT            IDENTITY(1,1) NOT NULL,
    Title          NVARCHAR(200)  NOT NULL,
    Author         NVARCHAR(150)  NOT NULL,
    ISBN           VARCHAR(17)    NOT NULL,
    CategoryID     INT            NOT NULL,
    Publisher      NVARCHAR(120)  NULL,
    PublishedYear  SMALLINT       NULL,
    TotalCopies    INT            NOT NULL CONSTRAINT DF_Books_TotalCopies DEFAULT (1),
    CreatedAt      DATETIME2(0)   NOT NULL CONSTRAINT DF_Books_CreatedAt   DEFAULT (SYSDATETIME()),

    CONSTRAINT PK_Books             PRIMARY KEY CLUSTERED (BookID),
    CONSTRAINT UQ_Books_ISBN        UNIQUE (ISBN),
    CONSTRAINT FK_Books_Categories  FOREIGN KEY (CategoryID) REFERENCES dbo.Categories (CategoryID),
    CONSTRAINT CK_Books_Copies      CHECK (TotalCopies BETWEEN 0 AND 500),
    CONSTRAINT CK_Books_Year        CHECK (PublishedYear IS NULL OR PublishedYear BETWEEN 1450 AND 2100)
);
GO

/* ---------------------------------------------------------------------
   BookTransactions — every borrowing ever made.
   Returned rows are KEPT forever: they are the history that all
   reading analytics are calculated from.

   TransactionStatus stores the physical state ('Issued' / 'Returned').
   "Overdue" is NOT stored — it is derived (Issued AND DueDate < today)
   in dbo.vw_BorrowingDetails, so it can never go stale.
   --------------------------------------------------------------------- */
CREATE TABLE dbo.BookTransactions
(
    TransactionID      INT          IDENTITY(1,1) NOT NULL,
    BookID             INT          NOT NULL,
    MemberID           INT          NOT NULL,
    IssueDate          DATE         NOT NULL CONSTRAINT DF_Tx_IssueDate DEFAULT (CAST(GETDATE() AS DATE)),
    DueDate            DATE         NOT NULL,
    ReturnDate         DATE         NULL,
    TransactionStatus  VARCHAR(10)  NOT NULL CONSTRAINT DF_Tx_Status DEFAULT ('Issued'),

    CONSTRAINT PK_BookTransactions  PRIMARY KEY CLUSTERED (TransactionID),
    CONSTRAINT FK_Tx_Books          FOREIGN KEY (BookID)   REFERENCES dbo.Books   (BookID),
    CONSTRAINT FK_Tx_Members        FOREIGN KEY (MemberID) REFERENCES dbo.Members (MemberID),
    CONSTRAINT CK_Tx_Status         CHECK (TransactionStatus IN ('Issued', 'Returned')),
    CONSTRAINT CK_Tx_DueDate        CHECK (DueDate >= IssueDate),
    CONSTRAINT CK_Tx_ReturnDate     CHECK (ReturnDate IS NULL OR ReturnDate >= IssueDate),
    -- Status and ReturnDate must agree with each other
    CONSTRAINT CK_Tx_StatusReturn   CHECK (
        (TransactionStatus = 'Issued'   AND ReturnDate IS NULL) OR
        (TransactionStatus = 'Returned' AND ReturnDate IS NOT NULL)
    )
);
GO

/* =====================================================================
   2. INDEXES — chosen for the dashboard's most frequent query paths
   ===================================================================== */
CREATE NONCLUSTERED INDEX IX_Books_CategoryID      ON dbo.Books (CategoryID) INCLUDE (Title, Author, TotalCopies);
CREATE NONCLUSTERED INDEX IX_Books_Title           ON dbo.Books (Title);
CREATE NONCLUSTERED INDEX IX_Members_FullName      ON dbo.Members (FullName);
CREATE NONCLUSTERED INDEX IX_Members_Status        ON dbo.Members (MemberStatus) INCLUDE (DateOfBirth, JoinedDate);
CREATE NONCLUSTERED INDEX IX_Tx_MemberID           ON dbo.BookTransactions (MemberID)  INCLUDE (BookID, IssueDate, TransactionStatus);
CREATE NONCLUSTERED INDEX IX_Tx_BookID             ON dbo.BookTransactions (BookID)    INCLUDE (MemberID, IssueDate, TransactionStatus);
CREATE NONCLUSTERED INDEX IX_Tx_IssueDate          ON dbo.BookTransactions (IssueDate) INCLUDE (BookID, MemberID);
-- Filtered index: "currently issued" lookups only touch open loans
CREATE NONCLUSTERED INDEX IX_Tx_OpenLoans          ON dbo.BookTransactions (DueDate)   INCLUDE (BookID, MemberID)
    WHERE TransactionStatus = 'Issued';
GO

/* =====================================================================
   3. AGE-GROUP FUNCTION
   Inline table-valued function (fast: SQL Server expands it into the
   calling query like a macro). Used with CROSS APPLY.

   Age = whole years between DateOfBirth and @AsOfDate.
   DATEDIFF(YEAR, ...) only counts year boundaries, so we subtract 1
   when the birthday has not happened yet in the @AsOfDate year.
   ===================================================================== */
CREATE FUNCTION dbo.fn_AgeGroup
(
    @DateOfBirth DATE,
    @AsOfDate    DATE
)
RETURNS TABLE
AS
RETURN
(
    SELECT
        a.Age,
        AgeGroup = CASE
                       WHEN a.Age < 13              THEN 'Under 13'
                       WHEN a.Age BETWEEN 13 AND 17 THEN '13-17'
                       WHEN a.Age BETWEEN 18 AND 25 THEN '18-25'
                       WHEN a.Age BETWEEN 26 AND 35 THEN '26-35'
                       WHEN a.Age BETWEEN 36 AND 50 THEN '36-50'
                       ELSE '51+'
                   END,
        AgeGroupOrder = CASE
                       WHEN a.Age < 13              THEN 1
                       WHEN a.Age BETWEEN 13 AND 17 THEN 2
                       WHEN a.Age BETWEEN 18 AND 25 THEN 3
                       WHEN a.Age BETWEEN 26 AND 35 THEN 4
                       WHEN a.Age BETWEEN 36 AND 50 THEN 5
                       ELSE 6
                   END
    FROM (
        SELECT Age = DATEDIFF(YEAR, @DateOfBirth, @AsOfDate)
                     - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, @DateOfBirth, @AsOfDate), @DateOfBirth) > @AsOfDate
                            THEN 1 ELSE 0 END
    ) AS a
);
GO

/* =====================================================================
   4. VIEWS
   ===================================================================== */

/* ---------------------------------------------------------------------
   vw_MemberProfile — members with their CURRENT age and age group.
   Used by the Members page and demographic charts.
   --------------------------------------------------------------------- */
CREATE VIEW dbo.vw_MemberProfile
AS
SELECT
    m.MemberID,
    m.FullName,
    m.Email,
    m.DateOfBirth,
    m.Phone,
    m.JoinedDate,
    m.MemberStatus,
    ag.Age,
    ag.AgeGroup,
    ag.AgeGroupOrder
FROM dbo.Members AS m
CROSS APPLY dbo.fn_AgeGroup(m.DateOfBirth, CAST(GETDATE() AS DATE)) AS ag;
GO

/* ---------------------------------------------------------------------
   vw_BorrowingDetails — THE analytics base view.
   One row per borrowing (returned AND still-issued rows are both kept),
   joined to book, category and member.

   Age group is calculated AT THE TIME OF BORROWING (IssueDate), so a
   book borrowed by a 17-year-old stays a "13-17" borrowing even after
   that member turns 18. This keeps historical trends honest.

   Privacy: no email / phone / DOB columns are exposed here, so charts
   built on this view cannot leak personal contact details.
   --------------------------------------------------------------------- */
CREATE VIEW dbo.vw_BorrowingDetails
AS
SELECT
    t.TransactionID,
    t.IssueDate,
    t.DueDate,
    t.ReturnDate,
    t.TransactionStatus,
    EffectiveStatus = CASE
                          WHEN t.TransactionStatus = 'Returned'               THEN 'Returned'
                          WHEN t.DueDate < CAST(GETDATE() AS DATE)            THEN 'Overdue'
                          ELSE 'Issued'
                      END,
    DaysOverdue     = CASE
                          WHEN t.TransactionStatus = 'Issued' AND t.DueDate < CAST(GETDATE() AS DATE)
                              THEN DATEDIFF(DAY, t.DueDate, CAST(GETDATE() AS DATE))
                          WHEN t.TransactionStatus = 'Returned' AND t.ReturnDate > t.DueDate
                              THEN DATEDIFF(DAY, t.DueDate, t.ReturnDate)
                          ELSE 0
                      END,
    IssueMonth      = DATEFROMPARTS(YEAR(t.IssueDate), MONTH(t.IssueDate), 1),
    b.BookID,
    b.Title,
    b.Author,
    c.CategoryID,
    c.CategoryName,
    m.MemberID,
    m.FullName      AS MemberName,
    m.MemberStatus,
    ag.Age          AS AgeAtBorrow,
    ag.AgeGroup,
    ag.AgeGroupOrder
FROM dbo.BookTransactions AS t
INNER JOIN dbo.Books      AS b ON b.BookID     = t.BookID
INNER JOIN dbo.Categories AS c ON c.CategoryID = b.CategoryID
INNER JOIN dbo.Members    AS m ON m.MemberID   = t.MemberID
CROSS APPLY dbo.fn_AgeGroup(m.DateOfBirth, t.IssueDate) AS ag;
GO

/* ---------------------------------------------------------------------
   vw_BookInventory — every book with live availability and popularity.
   LEFT JOIN keeps books that have never been borrowed (count = 0).
   --------------------------------------------------------------------- */
CREATE VIEW dbo.vw_BookInventory
AS
SELECT
    b.BookID,
    b.Title,
    b.Author,
    b.ISBN,
    b.CategoryID,
    c.CategoryName,
    b.Publisher,
    b.PublishedYear,
    b.TotalCopies,
    CopiesIssued     = ISNULL(s.CopiesIssued, 0),
    CopiesAvailable  = b.TotalCopies - ISNULL(s.CopiesIssued, 0),
    TimesBorrowed    = ISNULL(s.TimesBorrowed, 0),
    UniqueReaders    = ISNULL(s.UniqueReaders, 0),
    LastBorrowed     = s.LastBorrowed
FROM dbo.Books AS b
INNER JOIN dbo.Categories AS c ON c.CategoryID = b.CategoryID
LEFT JOIN (
    SELECT
        BookID,
        TimesBorrowed = COUNT(*),
        UniqueReaders = COUNT(DISTINCT MemberID),
        CopiesIssued  = SUM(CASE WHEN TransactionStatus = 'Issued' THEN 1 ELSE 0 END),
        LastBorrowed  = MAX(IssueDate)
    FROM dbo.BookTransactions
    GROUP BY BookID
) AS s ON s.BookID = b.BookID;
GO

/* ---------------------------------------------------------------------
   vw_MemberReadingSummary — per-member totals + favourite category.
   Favourite category = category the member borrowed most often
   (ties broken by most recent borrowing), chosen with ROW_NUMBER().
   --------------------------------------------------------------------- */
CREATE VIEW dbo.vw_MemberReadingSummary
AS
WITH CategoryCounts AS
(
    SELECT
        t.MemberID,
        c.CategoryName,
        Borrowings   = COUNT(*),
        LastBorrowed = MAX(t.IssueDate)
    FROM dbo.BookTransactions AS t
    INNER JOIN dbo.Books      AS b ON b.BookID     = t.BookID
    INNER JOIN dbo.Categories AS c ON c.CategoryID = b.CategoryID
    GROUP BY t.MemberID, c.CategoryName
),
RankedCategories AS
(
    SELECT *,
           rn = ROW_NUMBER() OVER (PARTITION BY MemberID ORDER BY Borrowings DESC, LastBorrowed DESC)
    FROM CategoryCounts
)
SELECT
    p.MemberID,
    p.FullName,
    p.Email,
    p.Phone,
    p.DateOfBirth,
    p.Age,
    p.AgeGroup,
    p.AgeGroupOrder,
    p.JoinedDate,
    p.MemberStatus,
    TotalBorrowed     = ISNULL(tx.TotalBorrowed, 0),
    CurrentlyIssued   = ISNULL(tx.CurrentlyIssued, 0),
    OverdueCount      = ISNULL(tx.OverdueCount, 0),
    LastBorrowed      = tx.LastBorrowed,
    FavouriteCategory = rc.CategoryName
FROM dbo.vw_MemberProfile AS p
LEFT JOIN (
    SELECT
        MemberID,
        TotalBorrowed   = COUNT(*),
        CurrentlyIssued = SUM(CASE WHEN TransactionStatus = 'Issued' THEN 1 ELSE 0 END),
        OverdueCount    = SUM(CASE WHEN TransactionStatus = 'Issued' AND DueDate < CAST(GETDATE() AS DATE) THEN 1 ELSE 0 END),
        LastBorrowed    = MAX(IssueDate)
    FROM dbo.BookTransactions
    GROUP BY MemberID
) AS tx ON tx.MemberID = p.MemberID
LEFT JOIN RankedCategories AS rc
       ON rc.MemberID = p.MemberID AND rc.rn = 1;
GO

/* =====================================================================
   5. STORED PROCEDURES
   ===================================================================== */

/* ---------------------------------------------------------------------
   usp_IssueBook — issue a book to a member, enforcing library rules:
     * member exists and is Active
     * member holds fewer than @MaxLoans books
     * member has no overdue books
     * member does not already hold this same title
     * at least one copy is available
   Runs inside a transaction with UPDLOCK so two librarians cannot
   issue the last copy at the same moment.
   Error numbers 50001-50009 are caught by the Flask API and shown
   to the user as friendly messages.
   --------------------------------------------------------------------- */
CREATE PROCEDURE dbo.usp_IssueBook
    @BookID    INT,
    @MemberID  INT,
    @LoanDays  INT = 14,
    @MaxLoans  INT = 5
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Today DATE = CAST(GETDATE() AS DATE);

    IF @LoanDays NOT BETWEEN 1 AND 90
        THROW 50009, 'Loan period must be between 1 and 90 days.', 1;

    BEGIN TRANSACTION;

        DECLARE @Status VARCHAR(10);
        SELECT @Status = MemberStatus FROM dbo.Members WITH (UPDLOCK, HOLDLOCK) WHERE MemberID = @MemberID;

        IF @Status IS NULL
            THROW 50001, 'Member not found.', 1;
        IF @Status <> 'Active'
            THROW 50002, 'Member is not active, so books cannot be issued.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.Books WHERE BookID = @BookID)
            THROW 50003, 'Book not found.', 1;

        IF EXISTS (SELECT 1 FROM dbo.BookTransactions
                   WHERE MemberID = @MemberID AND TransactionStatus = 'Issued' AND DueDate < @Today)
            THROW 50004, 'Member has overdue books. Please return them first.', 1;

        IF (SELECT COUNT(*) FROM dbo.BookTransactions
            WHERE MemberID = @MemberID AND TransactionStatus = 'Issued') >= @MaxLoans
            THROW 50005, 'Member has reached the maximum number of books on loan.', 1;

        IF EXISTS (SELECT 1 FROM dbo.BookTransactions
                   WHERE MemberID = @MemberID AND BookID = @BookID AND TransactionStatus = 'Issued')
            THROW 50006, 'Member already has a copy of this book.', 1;

        DECLARE @Available INT;
        SELECT @Available = b.TotalCopies
                            - (SELECT COUNT(*) FROM dbo.BookTransactions t WITH (UPDLOCK, HOLDLOCK)
                               WHERE t.BookID = b.BookID AND t.TransactionStatus = 'Issued')
        FROM dbo.Books AS b WITH (UPDLOCK, HOLDLOCK)
        WHERE b.BookID = @BookID;

        IF @Available <= 0
            THROW 50007, 'No copies of this book are available right now.', 1;

        INSERT INTO dbo.BookTransactions (BookID, MemberID, IssueDate, DueDate, TransactionStatus)
        VALUES (@BookID, @MemberID, @Today, DATEADD(DAY, @LoanDays, @Today), 'Issued');

        DECLARE @NewID INT = SCOPE_IDENTITY();

    COMMIT TRANSACTION;

    SELECT TransactionID, BookID, MemberID, IssueDate, DueDate, TransactionStatus
    FROM dbo.BookTransactions
    WHERE TransactionID = @NewID;
END
GO

/* ---------------------------------------------------------------------
   usp_ReturnBook — mark a loan as returned. Returns the updated row
   plus how many days late it was (0 if on time).
   --------------------------------------------------------------------- */
CREATE PROCEDURE dbo.usp_ReturnBook
    @TransactionID INT,
    @ReturnDate    DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @ReturnDate = ISNULL(@ReturnDate, CAST(GETDATE() AS DATE));

    DECLARE @Status VARCHAR(10), @IssueDate DATE;
    SELECT @Status = TransactionStatus, @IssueDate = IssueDate
    FROM dbo.BookTransactions WHERE TransactionID = @TransactionID;

    IF @Status IS NULL
        THROW 50011, 'Transaction not found.', 1;
    IF @Status = 'Returned'
        THROW 50012, 'This book has already been returned.', 1;
    IF @ReturnDate < @IssueDate
        THROW 50013, 'Return date cannot be before the issue date.', 1;

    UPDATE dbo.BookTransactions
    SET    ReturnDate = @ReturnDate,
           TransactionStatus = 'Returned'
    WHERE  TransactionID = @TransactionID;

    SELECT TransactionID, BookID, MemberID, IssueDate, DueDate, ReturnDate, TransactionStatus,
           DaysLate = CASE WHEN ReturnDate > DueDate THEN DATEDIFF(DAY, DueDate, ReturnDate) ELSE 0 END
    FROM dbo.BookTransactions
    WHERE TransactionID = @TransactionID;
END
GO

/* ---------------------------------------------------------------------
   usp_GetMemberProfile — everything the member profile drawer needs,
   returned as THREE result sets:
     1) member summary   2) category preferences   3) borrowing history
   --------------------------------------------------------------------- */
CREATE PROCEDURE dbo.usp_GetMemberProfile
    @MemberID INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT * FROM dbo.vw_MemberReadingSummary WHERE MemberID = @MemberID;

    SELECT
        CategoryName,
        Borrowings = COUNT(*),
        Share      = CAST(100.0 * COUNT(*) / NULLIF(SUM(COUNT(*)) OVER (), 0) AS DECIMAL(5,1))
    FROM dbo.vw_BorrowingDetails
    WHERE MemberID = @MemberID
    GROUP BY CategoryName
    ORDER BY Borrowings DESC, CategoryName;

    SELECT TransactionID, BookID, Title, Author, CategoryName,
           IssueDate, DueDate, ReturnDate, EffectiveStatus, DaysOverdue
    FROM dbo.vw_BorrowingDetails
    WHERE MemberID = @MemberID
    ORDER BY IssueDate DESC, TransactionID DESC;
END
GO

/* ---------------------------------------------------------------------
   usp_ReadingPreferencesByAgeGroup — for every age group, the most
   borrowed category (RANK() so genuine ties are all shown), with the
   group's total borrowings. Optional date range and category filter.
   --------------------------------------------------------------------- */
CREATE PROCEDURE dbo.usp_ReadingPreferencesByAgeGroup
    @FromDate   DATE = NULL,
    @ToDate     DATE = NULL,
    @CategoryID INT  = NULL
AS
BEGIN
    SET NOCOUNT ON;

    WITH Filtered AS
    (
        SELECT AgeGroup, AgeGroupOrder, CategoryName
        FROM dbo.vw_BorrowingDetails
        WHERE (@FromDate   IS NULL OR IssueDate >= @FromDate)
          AND (@ToDate     IS NULL OR IssueDate <= @ToDate)
          AND (@CategoryID IS NULL OR CategoryID = @CategoryID)
    ),
    Counts AS
    (
        SELECT AgeGroup, AgeGroupOrder, CategoryName, Borrowings = COUNT(*)
        FROM Filtered
        GROUP BY AgeGroup, AgeGroupOrder, CategoryName
    ),
    Ranked AS
    (
        SELECT *,
               GroupTotal = SUM(Borrowings) OVER (PARTITION BY AgeGroup),
               CatRank    = RANK()          OVER (PARTITION BY AgeGroup ORDER BY Borrowings DESC)
        FROM Counts
    )
    SELECT AgeGroup, AgeGroupOrder, CategoryName AS TopCategory, Borrowings, GroupTotal,
           SharePct = CAST(100.0 * Borrowings / GroupTotal AS DECIMAL(5,1))
    FROM Ranked
    WHERE CatRank = 1
    ORDER BY AgeGroupOrder, CategoryName;
END
GO

/* ---------------------------------------------------------------------
   usp_DashboardSummary — the six KPI cards in one round trip.
   --------------------------------------------------------------------- */
CREATE PROCEDURE dbo.usp_DashboardSummary
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Today DATE = CAST(GETDATE() AS DATE);

    SELECT
        TotalMembers     = (SELECT COUNT(*) FROM dbo.Members),
        ActiveMembers    = (SELECT COUNT(*) FROM dbo.Members WHERE MemberStatus = 'Active'),
        TotalTitles      = (SELECT COUNT(*) FROM dbo.Books),
        TotalCopies      = (SELECT ISNULL(SUM(TotalCopies), 0) FROM dbo.Books),
        TotalBorrowings  = (SELECT COUNT(*) FROM dbo.BookTransactions),
        CurrentlyIssued  = (SELECT COUNT(*) FROM dbo.BookTransactions WHERE TransactionStatus = 'Issued'),
        OverdueBooks     = (SELECT COUNT(*) FROM dbo.BookTransactions WHERE TransactionStatus = 'Issued' AND DueDate < @Today),
        BorrowingsLast30 = (SELECT COUNT(*) FROM dbo.BookTransactions WHERE IssueDate >= DATEADD(DAY, -30, @Today)),
        BorrowingsPrev30 = (SELECT COUNT(*) FROM dbo.BookTransactions WHERE IssueDate >= DATEADD(DAY, -60, @Today)
                                                                          AND IssueDate <  DATEADD(DAY, -30, @Today)),
        NewMembersLast30 = (SELECT COUNT(*) FROM dbo.Members WHERE JoinedDate >= DATEADD(DAY, -30, @Today)),
        ReadersLast90    = (SELECT COUNT(DISTINCT MemberID) FROM dbo.BookTransactions WHERE IssueDate >= DATEADD(DAY, -90, @Today));
END
GO

/* =====================================================================
   6. SAMPLE DATA  —  *** SYNTHETIC — FOR DEMO AND TESTING ONLY ***

   * Every member is fictional. Emails use the reserved domain
     example.com and phone numbers use the invalid +91 00000 range,
     so no real person can be contacted.
   * Book titles/authors are real, well-known books; ISBNs are
     synthetic (prefix 979-8-SAMPLE) and NOT real ISBNs.
   * All dates are RELATIVE to the day you run this script
     (DATEADD from GETDATE()), so the dashboard always shows the
     last 24 months of activity no matter when or where you install it.
   * Generated by database/tools/generate_sample_data.py (fixed random
     seed, so every install gets identical data).
   ===================================================================== */
-- <<SAMPLE DATA START>>
-- Generated by database/tools/generate_sample_data.py — do not edit by hand.
-- Members: 164  |  Books: 80  |  Borrowings: 1854

-- 6.1 Categories ---------------------------------------------------------
INSERT INTO dbo.Categories (CategoryName, Description) VALUES
    (N'Education', N'Textbooks, exam preparation, encyclopaedias and study guides.'),
    (N'Technology', N'Programming, computing, engineering and the digital world.'),
    (N'Science', N'Physics, biology, astronomy and popular science.'),
    (N'Philosophy', N'Classical and modern philosophy, ethics and thought.'),
    (N'Fiction', N'Novels and stories across all genres.'),
    (N'History', N'World, Indian and military history, biographies of eras.'),
    (N'Business', N'Management, entrepreneurship, finance and strategy.'),
    (N'Psychology', N'Human behaviour, cognition and mental well-being.'),
    (N'Self Development', N'Habits, productivity, communication and growth.'),
    (N'Literature', N'Classic literature, poetry and literary criticism.');
GO

-- 6.2 Books (real titles, SYNTHETIC ISBNs) --------------------------------
INSERT INTO dbo.Books (Title, Author, ISBN, CategoryID, Publisher, PublishedYear, TotalCopies) VALUES
    (N'NCERT Mathematics Class 10', N'NCERT', '979-8-00000001-4', 1, N'NCERT', 2023, 6),
    (N'Oxford Student Atlas for India', N'Oxford University Press', '979-8-00000002-1', 1, N'Oxford University Press', 2022, 4),
    (N'Children''s Illustrated Encyclopedia', N'DK', '979-8-00000003-8', 1, N'Dorling Kindersley', 2021, 4),
    (N'Word Power Made Easy', N'Norman Lewis', '979-8-00000004-5', 1, N'Penguin', 2015, 5),
    (N'Quantitative Aptitude for Competitive Examinations', N'R.S. Aggarwal', '979-8-00000005-2', 1, N'S. Chand', 2022, 6),
    (N'High School English Grammar and Composition', N'Wren & Martin', '979-8-00000006-9', 1, N'S. Chand', 2020, 5),
    (N'Concepts of Physics Vol. 1', N'H.C. Verma', '979-8-00000007-6', 1, N'Bharati Bhawan', 2019, 5),
    (N'How to Read a Book', N'Mortimer J. Adler', '979-8-00000008-3', 1, N'Simon & Schuster', 1972, 2),
    (N'Clean Code', N'Robert C. Martin', '979-8-00000009-0', 2, N'Prentice Hall', 2008, 5),
    (N'Head First Java', N'Kathy Sierra & Bert Bates', '979-8-00000010-6', 2, N'O''Reilly Media', 2022, 5),
    (N'Introduction to Algorithms', N'Cormen, Leiserson, Rivest & Stein', '979-8-00000011-3', 2, N'MIT Press', 2022, 4),
    (N'Designing Data-Intensive Applications', N'Martin Kleppmann', '979-8-00000012-0', 2, N'O''Reilly Media', 2017, 3),
    (N'The Pragmatic Programmer', N'David Thomas & Andrew Hunt', '979-8-00000013-7', 2, N'Addison-Wesley', 2019, 4),
    (N'Python Crash Course', N'Eric Matthes', '979-8-00000014-4', 2, N'No Starch Press', 2023, 5),
    (N'Computer Networking: A Top-Down Approach', N'Kurose & Ross', '979-8-00000015-1', 2, N'Pearson', 2021, 3),
    (N'Hello World: How to be Human in the Age of the Machine', N'Hannah Fry', '979-8-00000016-8', 2, N'W. W. Norton', 2018, 2),
    (N'Spring in Action', N'Craig Walls', '979-8-00000017-5', 2, N'Manning', 2022, 3),
    (N'A Brief History of Time', N'Stephen Hawking', '979-8-00000018-2', 3, N'Bantam', 1988, 4),
    (N'Cosmos', N'Carl Sagan', '979-8-00000019-9', 3, N'Random House', 1980, 3),
    (N'The Selfish Gene', N'Richard Dawkins', '979-8-00000020-5', 3, N'Oxford University Press', 1976, 3),
    (N'Brief Answers to the Big Questions', N'Stephen Hawking', '979-8-00000021-2', 3, N'Bantam', 2018, 3),
    (N'The Gene: An Intimate History', N'Siddhartha Mukherjee', '979-8-00000022-9', 3, N'Scribner', 2016, 3),
    (N'Astrophysics for People in a Hurry', N'Neil deGrasse Tyson', '979-8-00000023-6', 3, N'W. W. Norton', 2017, 4),
    (N'Wings of Fire', N'A.P.J. Abdul Kalam', '979-8-00000024-3', 3, N'Universities Press', 1999, 5),
    (N'The Elegant Universe', N'Brian Greene', '979-8-00000025-0', 3, N'W. W. Norton', 1999, 2),
    (N'Meditations', N'Marcus Aurelius', '979-8-00000026-7', 4, N'Penguin Classics', 2006, 4),
    (N'The Republic', N'Plato', '979-8-00000027-4', 4, N'Penguin Classics', 2007, 3),
    (N'Beyond Good and Evil', N'Friedrich Nietzsche', '979-8-00000028-1', 4, N'Penguin Classics', 2003, 2),
    (N'Sophie''s World', N'Jostein Gaarder', '979-8-00000029-8', 4, N'Phoenix', 1995, 3),
    (N'The Bhagavad Gita', N'Eknath Easwaran (trans.)', '979-8-00000030-4', 4, N'Nilgiri Press', 2007, 4),
    (N'Man''s Search for Meaning', N'Viktor E. Frankl', '979-8-00000031-1', 4, N'Beacon Press', 2006, 4),
    (N'The Myth of Sisyphus', N'Albert Camus', '979-8-00000032-8', 4, N'Vintage', 1991, 2),
    (N'Critique of Pure Reason', N'Immanuel Kant', '979-8-00000033-5', 4, N'Cambridge University Press', 1999, 1),
    (N'Harry Potter and the Philosopher''s Stone', N'J.K. Rowling', '979-8-00000034-2', 5, N'Bloomsbury', 1997, 6),
    (N'Charlotte''s Web', N'E.B. White', '979-8-00000035-9', 5, N'HarperCollins', 1952, 4),
    (N'Matilda', N'Roald Dahl', '979-8-00000036-6', 5, N'Puffin', 1988, 4),
    (N'The Alchemist', N'Paulo Coelho', '979-8-00000037-3', 5, N'HarperOne', 1993, 5),
    (N'The Hunger Games', N'Suzanne Collins', '979-8-00000038-0', 5, N'Scholastic', 2008, 4),
    (N'Project Hail Mary', N'Andy Weir', '979-8-00000039-7', 5, N'Ballantine', 2021, 3),
    (N'The White Tiger', N'Aravind Adiga', '979-8-00000040-3', 5, N'HarperCollins India', 2008, 3),
    (N'Malgudi Days', N'R.K. Narayan', '979-8-00000041-0', 5, N'Indian Thought Publications', 1943, 4),
    (N'Wonder', N'R.J. Palacio', '979-8-00000042-7', 5, N'Knopf', 2012, 4),
    (N'Sapiens: A Brief History of Humankind', N'Yuval Noah Harari', '979-8-00000043-4', 6, N'Harper', 2015, 5),
    (N'India After Gandhi', N'Ramachandra Guha', '979-8-00000044-1', 6, N'Picador', 2007, 3),
    (N'The Discovery of India', N'Jawaharlal Nehru', '979-8-00000045-8', 6, N'Penguin India', 1946, 3),
    (N'Guns, Germs, and Steel', N'Jared Diamond', '979-8-00000046-5', 6, N'W. W. Norton', 1997, 3),
    (N'The Anarchy', N'William Dalrymple', '979-8-00000047-2', 6, N'Bloomsbury', 2019, 3),
    (N'Freedom at Midnight', N'Larry Collins & Dominique Lapierre', '979-8-00000048-9', 6, N'Vikas', 1975, 3),
    (N'The Silk Roads', N'Peter Frankopan', '979-8-00000049-6', 6, N'Bloomsbury', 2015, 2),
    (N'A People''s History of the United States', N'Howard Zinn', '979-8-00000050-2', 6, N'Harper Perennial', 1980, 1),
    (N'Zero to One', N'Peter Thiel', '979-8-00000051-9', 7, N'Crown Business', 2014, 4),
    (N'The Lean Startup', N'Eric Ries', '979-8-00000052-6', 7, N'Crown Business', 2011, 4),
    (N'Rich Dad Poor Dad', N'Robert T. Kiyosaki', '979-8-00000053-3', 7, N'Plata Publishing', 1997, 5),
    (N'The Psychology of Money', N'Morgan Housel', '979-8-00000054-0', 7, N'Harriman House', 2020, 5),
    (N'Good to Great', N'Jim Collins', '979-8-00000055-7', 7, N'HarperBusiness', 2001, 3),
    (N'The Intelligent Investor', N'Benjamin Graham', '979-8-00000056-4', 7, N'Harper', 2006, 3),
    (N'Shoe Dog', N'Phil Knight', '979-8-00000057-1', 7, N'Scribner', 2016, 3),
    (N'The Hard Thing About Hard Things', N'Ben Horowitz', '979-8-00000058-8', 7, N'HarperBusiness', 2014, 2),
    (N'Thinking, Fast and Slow', N'Daniel Kahneman', '979-8-00000059-5', 8, N'Farrar, Straus and Giroux', 2011, 4),
    (N'Influence: The Psychology of Persuasion', N'Robert B. Cialdini', '979-8-00000060-1', 8, N'Harper Business', 2006, 3),
    (N'Emotional Intelligence', N'Daniel Goleman', '979-8-00000061-8', 8, N'Bantam', 1995, 3),
    (N'Quiet', N'Susan Cain', '979-8-00000062-5', 8, N'Crown', 2012, 3),
    (N'The Body Keeps the Score', N'Bessel van der Kolk', '979-8-00000063-2', 8, N'Viking', 2014, 2),
    (N'Predictably Irrational', N'Dan Ariely', '979-8-00000064-9', 8, N'HarperCollins', 2008, 3),
    (N'Mindset', N'Carol S. Dweck', '979-8-00000065-6', 8, N'Random House', 2006, 4),
    (N'Atomic Habits', N'James Clear', '979-8-00000066-3', 9, N'Avery', 2018, 6),
    (N'Deep Work', N'Cal Newport', '979-8-00000067-0', 9, N'Grand Central', 2016, 4),
    (N'The 7 Habits of Highly Effective People', N'Stephen R. Covey', '979-8-00000068-7', 9, N'Free Press', 1989, 4),
    (N'Ikigai', N'Hector Garcia & Francesc Miralles', '979-8-00000069-4', 9, N'Penguin', 2017, 5),
    (N'How to Win Friends and Influence People', N'Dale Carnegie', '979-8-00000070-0', 9, N'Simon & Schuster', 1936, 4),
    (N'The Power of Your Subconscious Mind', N'Joseph Murphy', '979-8-00000071-7', 9, N'Prentice Hall', 1963, 3),
    (N'Can''t Hurt Me', N'David Goggins', '979-8-00000072-4', 9, N'Lioncrest', 2018, 3),
    (N'Pride and Prejudice', N'Jane Austen', '979-8-00000073-1', 10, N'Penguin Classics', 1813, 3),
    (N'Gitanjali', N'Rabindranath Tagore', '979-8-00000074-8', 10, N'Macmillan', 1912, 3),
    (N'One Hundred Years of Solitude', N'Gabriel Garcia Marquez', '979-8-00000075-5', 10, N'Harper Perennial', 1967, 3),
    (N'To Kill a Mockingbird', N'Harper Lee', '979-8-00000076-2', 10, N'J.B. Lippincott', 1960, 4),
    (N'The God of Small Things', N'Arundhati Roy', '979-8-00000077-9', 10, N'IndiaInk', 1997, 3),
    (N'1984', N'George Orwell', '979-8-00000078-6', 10, N'Secker & Warburg', 1949, 4),
    (N'Crime and Punishment', N'Fyodor Dostoevsky', '979-8-00000079-3', 10, N'Penguin Classics', 1866, 2),
    (N'Midnight''s Children', N'Salman Rushdie', '979-8-00000080-9', 10, N'Jonathan Cape', 1981, 2);
GO

-- 6.3 Members (SYNTHETIC people; dates relative to today) -----------------
CREATE TABLE #SeedMembers (SeedNo INT PRIMARY KEY, FullName NVARCHAR(120), Email NVARCHAR(254),
                          AgeDays INT, Phone VARCHAR(20), JoinedDaysAgo INT, MemberStatus VARCHAR(10));
INSERT INTO #SeedMembers VALUES
    (1, N'Aishwarya Joshi', N'aishwarya.joshi@example.com', 7826, '+91 00000 75191', 744, 'Active'),
    (2, N'Fatima Krishnan', N'fatima.krishnan@example.com', 12942, '+91 00000 18111', 727, 'Active'),
    (3, N'Arjun Nair', N'arjun.nair@example.com', 4658, '+91 00000 29606', 713, 'Active'),
    (4, N'Ananya Gowda', N'ananya.gowda@example.com', 12298, '+91 00000 28288', 709, 'Inactive'),
    (5, N'Daniel Thomas', N'daniel.thomas@example.com', 4925, '+91 00000 64439', 708, 'Active'),
    (6, N'Usha Murthy', N'usha.murthy@example.com', 12579, '+91 00000 90177', 703, 'Active'),
    (7, N'Darshan Banerjee', N'darshan.banerjee@example.com', 8745, '+91 00000 57127', 682, 'Active'),
    (8, N'Sandeep Sharma', N'sandeep.sharma@example.com', 7384, '+91 00000 97932', 651, 'Active'),
    (9, N'Manoj Singh', N'manoj.singh@example.com', 5753, '+91 00000 98718', 650, 'Active'),
    (10, N'Ananya Rao', N'ananya.rao@example.com', 10011, '+91 00000 23776', 647, 'Inactive'),
    (11, N'Pranav Iyer', N'pranav.iyer@example.com', 17664, '+91 00000 21444', 633, 'Active'),
    (12, N'Tejas Joshi', N'tejas.joshi@example.com', 6995, '+91 00000 42825', 620, 'Active'),
    (13, N'Venkatesh Patil', N'venkatesh.patil@example.com', 9421, '+91 00000 90392', 613, 'Active'),
    (14, N'Anil Menon', N'anil.menon@example.com', 7905, '+91 00000 88654', 612, 'Active'),
    (15, N'Sahana Chopra', N'sahana.chopra@example.com', 11163, '+91 00000 85842', 603, 'Inactive'),
    (16, N'Kavya Sharma', N'kavya.sharma@example.com', 7509, '+91 00000 96321', 601, 'Active'),
    (17, N'Tanvi Mehta', N'tanvi.mehta@example.com', 11895, '+91 00000 41938', 600, 'Active'),
    (18, N'Ananya Chopra', N'ananya.chopra@example.com', 12342, '+91 00000 39685', 599, 'Active'),
    (19, N'Daniel Naik', N'daniel.naik@example.com', 7905, '+91 00000 98148', 594, 'Active'),
    (20, N'Riya Naik', N'riya.naik@example.com', 14848, '+91 00000 69488', 593, 'Active'),
    (21, N'Maria Gowda', N'maria.gowda@example.com', 7170, '+91 00000 70098', 588, 'Active'),
    (22, N'Sandeep Nair', N'sandeep.nair@example.com', 6647, '+91 00000 80209', 579, 'Active'),
    (23, N'Sahana Shetty', N'sahana.shetty@example.com', 5636, '+91 00000 25731', 579, 'Active'),
    (24, N'Sneha Kamath', N'sneha.kamath@example.com', 12282, '+91 00000 15887', 576, 'Active'),
    (25, N'Vivek Hegde', N'vivek.hegde@example.com', 11426, '+91 00000 37435', 571, 'Active'),
    (26, N'Rohan George', N'rohan.george@example.com', 23466, '+91 00000 66597', 561, 'Active'),
    (27, N'Ritu Kumar', N'ritu.kumar@example.com', 7131, '+91 00000 64344', 558, 'Active'),
    (28, N'Usha Chopra', N'usha.chopra@example.com', 5800, '+91 00000 20122', 556, 'Active'),
    (29, N'Tejas Gupta', N'tejas.gupta@example.com', 10873, '+91 00000 45192', 556, 'Inactive'),
    (30, N'Pranav Thomas', N'pranav.thomas@example.com', 7458, '+91 00000 63303', 548, 'Active'),
    (31, N'Karthik Patil', N'karthik.patil@example.com', 8544, '+91 00000 74943', 547, 'Active'),
    (32, N'Aarav Verma', N'aarav.verma@example.com', 8078, '+91 00000 90622', 543, 'Active'),
    (33, N'Maria Kulkarni', N'maria.kulkarni@example.com', 3762, '+91 00000 23610', 534, 'Active'),
    (34, N'Shreyas Prasad', N'shreyas.prasad@example.com', 25363, '+91 00000 23231', 533, 'Active'),
    (35, N'Suresh George', N'suresh.george@example.com', 14176, '+91 00000 10520', 532, 'Active'),
    (36, N'Harish Hegde', N'harish.hegde@example.com', 17106, '+91 00000 15462', 522, 'Active'),
    (37, N'Ishaan Hegde', N'ishaan.hegde@example.com', 14019, '+91 00000 12079', 517, 'Active'),
    (38, N'Bhavya Nair', N'bhavya.nair@example.com', 7763, '+91 00000 98535', 517, 'Inactive'),
    (39, N'Sneha Krishnan', N'sneha.krishnan@example.com', 4255, '+91 00000 65442', 515, 'Active'),
    (40, N'Anil Reddy', N'anil.reddy@example.com', 6254, '+91 00000 99815', 513, 'Active'),
    (41, N'Swathi Reddy', N'swathi.reddy@example.com', 7163, '+91 00000 21077', 513, 'Active'),
    (42, N'Sushma Reddy', N'sushma.reddy@example.com', 12754, '+91 00000 18006', 511, 'Inactive'),
    (43, N'Akash Khan', N'akash.khan@example.com', 26558, '+91 00000 51491', 511, 'Active'),
    (44, N'Aditi Prasad', N'aditi.prasad@example.com', 7131, '+91 00000 73682', 511, 'Inactive'),
    (45, N'Deepa Krishnan', N'deepa.krishnan@example.com', 4845, '+91 00000 29029', 504, 'Active'),
    (46, N'Kiran Murthy', N'kiran.murthy@example.com', 10396, '+91 00000 88102', 497, 'Active'),
    (47, N'Rajesh Banerjee', N'rajesh.banerjee@example.com', 10851, '+91 00000 66321', 494, 'Inactive'),
    (48, N'Saanvi Kulkarni', N'saanvi.kulkarni@example.com', 8575, '+91 00000 94861', 492, 'Active'),
    (49, N'Vidya Chopra', N'vidya.chopra@example.com', 15038, '+91 00000 77430', 491, 'Active'),
    (50, N'Ishaan Shetty', N'ishaan.shetty@example.com', 6695, '+91 00000 20252', 491, 'Active'),
    (51, N'Swathi D''Souza', N'swathi.dsouza@example.com', 21660, '+91 00000 97896', 483, 'Active'),
    (52, N'Varun Agarwal', N'varun.agarwal@example.com', 9155, '+91 00000 83076', 480, 'Active'),
    (53, N'Harini Thomas', N'harini.thomas@example.com', 15831, '+91 00000 93106', 477, 'Active'),
    (54, N'Diya Fernandes', N'diya.fernandes@example.com', 7683, '+91 00000 78684', 476, 'Active'),
    (55, N'Fatima Bhat', N'fatima.bhat@example.com', 26409, '+91 00000 82682', 475, 'Active'),
    (56, N'Aarav George', N'aarav.george@example.com', 26247, '+91 00000 80402', 475, 'Active'),
    (57, N'Vihaan Murthy', N'vihaan.murthy@example.com', 4984, '+91 00000 34211', 474, 'Active'),
    (58, N'Priya Fernandes', N'priya.fernandes@example.com', 22214, '+91 00000 85660', 472, 'Active'),
    (59, N'Rahul George', N'rahul.george@example.com', 18214, '+91 00000 99423', 467, 'Active'),
    (60, N'Pranav Joshi', N'pranav.joshi@example.com', 8309, '+91 00000 39640', 465, 'Active'),
    (61, N'Pooja Kamath', N'pooja.kamath@example.com', 11114, '+91 00000 71592', 465, 'Active'),
    (62, N'Arjun Pillai', N'arjun.pillai@example.com', 3803, '+91 00000 57666', 461, 'Inactive'),
    (63, N'Ananya George', N'ananya.george@example.com', 11606, '+91 00000 65284', 461, 'Active'),
    (64, N'Rohan Sharma', N'rohan.sharma@example.com', 7174, '+91 00000 40415', 460, 'Active'),
    (65, N'Tanvi Khan', N'tanvi.khan@example.com', 7459, '+91 00000 35611', 460, 'Inactive'),
    (66, N'Pooja Bhat', N'pooja.bhat@example.com', 3469, '+91 00000 61401', 457, 'Active'),
    (67, N'Deepa Gupta', N'deepa.gupta@example.com', 10294, '+91 00000 67768', 455, 'Active'),
    (68, N'Keerthi Agarwal', N'keerthi.agarwal@example.com', 23383, '+91 00000 38672', 453, 'Active'),
    (69, N'Keerthi Reddy', N'keerthi.reddy@example.com', 24525, '+91 00000 66796', 447, 'Active'),
    (70, N'Prakash Prasad', N'prakash.prasad@example.com', 15441, '+91 00000 98035', 443, 'Active'),
    (71, N'Vidya Sharma', N'vidya.sharma@example.com', 5737, '+91 00000 44546', 442, 'Active'),
    (72, N'Rekha Chopra', N'rekha.chopra@example.com', 16119, '+91 00000 42514', 441, 'Active'),
    (73, N'Shreyas Kamath', N'shreyas.kamath@example.com', 8469, '+91 00000 24088', 441, 'Active'),
    (74, N'Riya Reddy', N'riya.reddy@example.com', 9540, '+91 00000 13943', 434, 'Active'),
    (75, N'Anil Iyer', N'anil.iyer@example.com', 6774, '+91 00000 28236', 427, 'Active'),
    (76, N'Swathi Kulkarni', N'swathi.kulkarni@example.com', 9371, '+91 00000 12442', 426, 'Active'),
    (77, N'Karthik Verma', N'karthik.verma@example.com', 6309, '+91 00000 19237', 424, 'Active'),
    (78, N'Tanvi Fernandes', N'tanvi.fernandes@example.com', 10651, '+91 00000 79833', 423, 'Active'),
    (79, N'Riya Das', N'riya.das@example.com', 20718, '+91 00000 74992', 420, 'Active'),
    (80, N'Vihaan Patil', N'vihaan.patil@example.com', 7601, '+91 00000 14141', 418, 'Active'),
    (81, N'Isha Reddy', N'isha.reddy@example.com', 21298, '+91 00000 38999', 418, 'Active'),
    (82, N'Abhishek Fernandes', N'abhishek.fernandes@example.com', 8345, '+91 00000 38648', 409, 'Inactive'),
    (83, N'Shruti Krishnan', N'shruti.krishnan@example.com', 17594, '+91 00000 88430', 406, 'Active'),
    (84, N'Shruti Bhat', N'shruti.bhat@example.com', 10837, '+91 00000 56545', 405, 'Active'),
    (85, N'Shruti Chopra', N'shruti.chopra@example.com', 5938, '+91 00000 86652', 403, 'Active'),
    (86, N'Abhishek Desai', N'abhishek.desai@example.com', 18149, '+91 00000 27480', 403, 'Active'),
    (87, N'Ananya Singh', N'ananya.singh@example.com', 13724, '+91 00000 97088', 400, 'Active'),
    (88, N'Priya Khan', N'priya.khan@example.com', 6669, '+91 00000 77468', 398, 'Active'),
    (89, N'Venkatesh Mehta', N'venkatesh.mehta@example.com', 4191, '+91 00000 42064', 397, 'Active'),
    (90, N'Divya Murthy', N'divya.murthy@example.com', 15791, '+91 00000 75947', 386, 'Active'),
    (91, N'Suresh Naik', N'suresh.naik@example.com', 8246, '+91 00000 29680', 386, 'Active'),
    (92, N'Harini George', N'harini.george@example.com', 6998, '+91 00000 73235', 381, 'Active'),
    (93, N'Rahul Das', N'rahul.das@example.com', 26259, '+91 00000 20566', 381, 'Inactive'),
    (94, N'Rahul Menon', N'rahul.menon@example.com', 6788, '+91 00000 14808', 379, 'Active'),
    (95, N'Geetha Sharma', N'geetha.sharma@example.com', 4620, '+91 00000 85705', 376, 'Inactive'),
    (96, N'Ayesha Kumar', N'ayesha.kumar@example.com', 4561, '+91 00000 46996', 375, 'Active'),
    (97, N'Sandeep Naik', N'sandeep.naik@example.com', 15536, '+91 00000 10293', 374, 'Active'),
    (98, N'Lakshmi Naik', N'lakshmi.naik@example.com', 13468, '+91 00000 58979', 373, 'Active'),
    (99, N'Kavya Pillai', N'kavya.pillai@example.com', 10009, '+91 00000 82300', 372, 'Active'),
    (100, N'Shreyas Naik', N'shreyas.naik@example.com', 8277, '+91 00000 76583', 362, 'Active'),
    (101, N'Keerthi Hegde', N'keerthi.hegde@example.com', 12115, '+91 00000 48391', 360, 'Active'),
    (102, N'Harini Joshi', N'harini.joshi@example.com', 12883, '+91 00000 79695', 350, 'Active'),
    (103, N'Shruti Kulkarni', N'shruti.kulkarni@example.com', 12067, '+91 00000 89103', 343, 'Active'),
    (104, N'Aditi Sharma', N'aditi.sharma@example.com', 6874, '+91 00000 29648', 342, 'Inactive'),
    (105, N'Kavya Chopra', N'kavya.chopra@example.com', 6518, '+91 00000 81850', 341, 'Active'),
    (106, N'Prakash Fernandes', N'prakash.fernandes@example.com', 15912, '+91 00000 99045', 340, 'Active'),
    (107, N'Joseph Krishnan', N'joseph.krishnan@example.com', 7203, '+91 00000 33036', 338, 'Active'),
    (108, N'Suresh Desai', N'suresh.desai@example.com', 9965, '+91 00000 82181', 332, 'Active'),
    (109, N'Deepa Shetty', N'deepa.shetty@example.com', 5695, '+91 00000 61403', 331, 'Active'),
    (110, N'Karthik Kamath', N'karthik.kamath@example.com', 4796, '+91 00000 11457', 329, 'Active'),
    (111, N'Tanvi Sharma', N'tanvi.sharma@example.com', 9695, '+91 00000 88283', 329, 'Active'),
    (112, N'Rohan Kamath', N'rohan.kamath@example.com', 11702, '+91 00000 98932', 328, 'Active'),
    (113, N'Saanvi Shenoy', N'saanvi.shenoy@example.com', 17605, '+91 00000 92482', 322, 'Active'),
    (114, N'Lakshmi Chopra', N'lakshmi.chopra@example.com', 3933, '+91 00000 82313', 320, 'Active'),
    (115, N'Siddharth Iyer', N'siddharth.iyer@example.com', 8520, '+91 00000 57096', 320, 'Active'),
    (116, N'Priya Desai', N'priya.desai@example.com', 12505, '+91 00000 85639', 315, 'Active'),
    (117, N'Karthik Rao', N'karthik.rao@example.com', 9708, '+91 00000 11806', 314, 'Active'),
    (118, N'Nikhil Menon', N'nikhil.menon@example.com', 7953, '+91 00000 87533', 313, 'Active'),
    (119, N'Ananya Desai', N'ananya.desai@example.com', 4596, '+91 00000 63905', 304, 'Active'),
    (120, N'Nandini Shetty', N'nandini.shetty@example.com', 7013, '+91 00000 87869', 301, 'Active'),
    (121, N'Mohammed Thomas', N'mohammed.thomas@example.com', 4839, '+91 00000 61541', 294, 'Active'),
    (122, N'Pranav Kamath', N'pranav.kamath@example.com', 23638, '+91 00000 71711', 290, 'Active'),
    (123, N'Geetha Banerjee', N'geetha.banerjee@example.com', 12606, '+91 00000 63982', 280, 'Active'),
    (124, N'Ravi Verma', N'ravi.verma@example.com', 18567, '+91 00000 59109', 277, 'Active'),
    (125, N'Sneha Singh', N'sneha.singh@example.com', 18866, '+91 00000 73089', 267, 'Active'),
    (126, N'Prakash Gowda', N'prakash.gowda@example.com', 24405, '+91 00000 31854', 255, 'Active'),
    (127, N'Saanvi Iyer', N'saanvi.iyer@example.com', 7024, '+91 00000 99238', 248, 'Inactive'),
    (128, N'Anjali Menon', N'anjali.menon@example.com', 10754, '+91 00000 55875', 246, 'Active'),
    (129, N'Riya Shenoy', N'riya.shenoy@example.com', 6421, '+91 00000 47970', 242, 'Inactive'),
    (130, N'Venkatesh Thomas', N'venkatesh.thomas@example.com', 10189, '+91 00000 46322', 230, 'Active'),
    (131, N'Joseph Fernandes', N'joseph.fernandes@example.com', 12030, '+91 00000 49894', 229, 'Active'),
    (132, N'Anjali Banerjee', N'anjali.banerjee@example.com', 4462, '+91 00000 77827', 227, 'Active'),
    (133, N'Akash Das', N'akash.das@example.com', 14729, '+91 00000 75639', 224, 'Active'),
    (134, N'Aditi Naik', N'aditi.naik@example.com', 10783, '+91 00000 43671', 215, 'Active'),
    (135, N'Prakash Rao', N'prakash.rao@example.com', 3224, '+91 00000 64810', 211, 'Active'),
    (136, N'Shruti Joshi', N'shruti.joshi@example.com', 23591, '+91 00000 16341', 206, 'Active'),
    (137, N'Ananya Sharma', N'ananya.sharma@example.com', 9278, '+91 00000 95354', 196, 'Active'),
    (138, N'Harish Khan', N'harish.khan@example.com', 16859, '+91 00000 83094', 141, 'Active'),
    (139, N'Tejas Khan', N'tejas.khan@example.com', 7637, '+91 00000 92476', 140, 'Active'),
    (140, N'Yash Naik', N'yash.naik@example.com', 17113, '+91 00000 71080', 139, 'Active'),
    (141, N'Siddharth Bhat', N'siddharth.bhat@example.com', 5745, '+91 00000 71930', 134, 'Active'),
    (142, N'Neha Patil', N'neha.patil@example.com', 8782, '+91 00000 40087', 125, 'Active'),
    (143, N'Venkatesh Agarwal', N'venkatesh.agarwal@example.com', 8699, '+91 00000 46174', 118, 'Active'),
    (144, N'Maria Verma', N'maria.verma@example.com', 22064, '+91 00000 29197', 117, 'Active'),
    (145, N'Maria Fernandes', N'maria.fernandes@example.com', 4065, '+91 00000 34139', 115, 'Suspended'),
    (146, N'Abhishek Kumar', N'abhishek.kumar@example.com', 15045, '+91 00000 72111', 107, 'Active'),
    (147, N'Priya Das', N'priya.das@example.com', 3003, '+91 00000 74470', 101, 'Active'),
    (148, N'Imran Chopra', N'imran.chopra@example.com', 5777, '+91 00000 78273', 81, 'Active'),
    (149, N'Vihaan Thomas', N'vihaan.thomas@example.com', 11446, '+91 00000 89829', 76, 'Inactive'),
    (150, N'Sandeep Rao', N'sandeep.rao@example.com', 13630, '+91 00000 48911', 66, 'Active'),
    (151, N'Ganesh Menon', N'ganesh.menon@example.com', 6156, '+91 00000 81139', 56, 'Active'),
    (152, N'Suresh Joshi', N'suresh.joshi@example.com', 6729, '+91 00000 31216', 51, 'Active'),
    (153, N'Kiran Naik', N'kiran.naik@example.com', 6976, '+91 00000 95230', 45, 'Inactive'),
    (154, N'Vihaan Das', N'vihaan.das@example.com', 7440, '+91 00000 39396', 38, 'Active'),
    (155, N'Manoj Verma', N'manoj.verma@example.com', 13440, '+91 00000 69913', 33, 'Active'),
    (156, N'Vidya Kulkarni', N'vidya.kulkarni@example.com', 4853, '+91 00000 30320', 31, 'Active'),
    (157, N'Suresh Verma', N'suresh.verma@example.com', 25384, '+91 00000 21730', 31, 'Inactive'),
    (158, N'Priya Joshi', N'priya.joshi@example.com', 5918, '+91 00000 68218', 28, 'Active'),
    (159, N'Kiran Das', N'kiran.das@example.com', 6070, '+91 00000 38151', 21, 'Active'),
    (160, N'Kiran Prasad', N'kiran.prasad@example.com', 12575, '+91 00000 68070', 21, 'Active'),
    (161, N'Shruti Hegde', N'shruti.hegde@example.com', 10648, '+91 00000 19949', 20, 'Suspended'),
    (162, N'Neha Gowda', N'neha.gowda@example.com', 13998, '+91 00000 44958', 11, 'Active'),
    (163, N'Aditya Banerjee', N'aditya.banerjee@example.com', 8841, '+91 00000 81847', 9, 'Active'),
    (164, N'Tejas Murthy', N'tejas.murthy@example.com', 5417, '+91 00000 87483', 7, 'Active');

DECLARE @Today DATE = CAST(GETDATE() AS DATE);
INSERT INTO dbo.Members (FullName, Email, DateOfBirth, Phone, JoinedDate, MemberStatus)
SELECT FullName, Email, DATEADD(DAY, -AgeDays, @Today), Phone, DATEADD(DAY, -JoinedDaysAgo, @Today), MemberStatus
FROM #SeedMembers ORDER BY SeedNo;   -- ORDER BY makes MemberID = SeedNo
DROP TABLE #SeedMembers;
GO

-- 6.4 Borrowing history (SYNTHETIC; dates relative to today) --------------
CREATE TABLE #SeedTx (SeedNo INT PRIMARY KEY, BookID INT, MemberID INT,
                     IssueDaysAgo INT, LoanDays INT, ReturnDaysAgo INT NULL);
INSERT INTO #SeedTx VALUES
    (1,53,4,690,14,666), (2,54,4,687,14,673), (3,41,4,681,14,661), (4,75,7,670,14,657), (5,68,1,665,14,654), (6,51,4,661,14,645), (7,68,1,656,14,650), (8,48,10,646,14,623),
    (9,9,4,639,14,619), (10,4,5,639,14,620), (11,3,8,636,14,623), (12,41,4,635,14,629), (13,51,2,634,14,611), (14,52,10,631,14,628), (15,52,6,628,14,619), (16,59,11,627,14,616),
    (17,30,1,624,14,610), (18,21,9,624,14,615), (19,49,7,620,14,600), (20,18,1,619,14,610), (21,24,5,619,14,605), (22,54,5,618,14,596), (23,4,9,616,14,612), (24,39,6,611,14,602),
    (25,63,13,607,14,598), (26,80,14,607,14,593), (27,31,4,606,14,591), (28,71,6,606,14,580), (29,9,9,605,14,600), (30,12,4,601,14,590), (31,14,5,601,14,581), (32,10,13,601,14,590),
    (33,53,14,601,14,587), (34,34,3,595,14,578), (35,34,10,595,14,585), (36,9,7,594,14,591), (37,63,20,592,14,570), (38,10,4,590,14,581), (39,13,7,590,14,563), (40,65,11,589,14,560),
    (41,5,4,584,14,574), (42,9,14,584,14,558), (43,49,15,584,14,559), (44,56,4,583,14,565), (45,62,11,582,14,568), (46,45,3,581,14,560), (47,66,16,581,14,568), (48,56,15,576,14,566),
    (49,57,11,575,14,562), (50,66,14,574,14,556), (51,59,4,571,14,556), (52,34,4,569,14,550), (53,37,23,568,14,559), (54,18,10,565,14,551), (55,4,21,565,14,554), (56,1,23,562,14,551),
    (57,17,4,561,14,558), (58,48,6,560,14,533), (59,72,18,558,14,542), (60,11,21,558,14,545), (61,24,23,557,14,544), (62,34,24,557,14,543), (63,70,16,555,14,539), (64,76,4,554,14,543),
    (65,66,25,553,14,541), (66,68,22,552,14,533), (67,54,23,551,14,534), (68,3,14,548,14,541), (69,9,14,547,14,523), (70,58,17,547,14,538), (71,27,18,546,14,521), (72,59,4,544,14,532),
    (73,7,21,544,14,538), (74,53,10,542,14,527), (75,78,22,541,14,526), (76,44,25,536,14,526), (77,16,12,535,14,510), (78,7,9,531,14,521), (79,66,17,531,14,523), (80,16,17,531,14,522),
    (81,23,34,531,14,519), (82,2,12,530,14,518), (83,18,14,528,14,516), (84,21,14,527,14,517), (85,56,24,527,14,517), (86,45,5,526,14,513), (87,10,20,525,14,509), (88,65,12,524,14,511),
    (89,34,4,523,14,512), (90,24,27,523,14,516), (91,54,4,522,14,504), (92,13,8,522,14,516), (93,69,32,522,14,513), (94,52,4,521,14,508), (95,11,20,521,14,510), (96,60,25,521,14,514),
    (97,53,36,520,14,511), (98,76,25,517,14,504), (99,48,34,517,14,495), (100,1,14,516,14,493), (101,4,19,513,14,502), (102,44,10,511,14,504), (103,75,34,510,14,492), (104,65,42,510,14,499),
    (105,2,34,509,14,499), (106,18,44,509,14,483), (107,35,9,507,14,483), (108,36,38,506,14,496), (109,56,15,503,14,487), (110,63,43,503,14,472), (111,18,1,502,14,493), (112,54,34,502,14,495),
    (113,45,16,501,14,482), (114,40,36,501,14,496), (115,11,32,500,14,491), (116,34,12,497,14,479), (117,2,23,495,14,488), (118,48,26,494,14,468), (119,9,30,494,14,471), (120,17,40,494,14,474),
    (121,7,44,494,14,488), (122,54,2,493,14,475), (123,3,44,493,14,480), (124,3,9,492,14,486), (125,29,43,492,14,483), (126,66,19,491,14,473), (127,53,37,491,14,482), (128,18,9,490,14,479),
    (129,1,33,490,14,472), (130,10,41,487,14,482), (131,3,9,486,14,469), (132,55,35,485,14,451), (133,32,35,485,14,472), (134,78,18,484,14,463), (135,10,8,483,14,462), (136,59,25,483,14,475),
    (137,53,25,482,14,476), (138,47,32,482,14,474), (139,66,48,482,14,468), (140,11,1,481,14,469), (141,41,8,481,14,471), (142,11,11,481,14,474), (143,35,15,481,14,467), (144,11,32,481,14,473),
    (145,61,49,480,14,468), (146,53,14,479,14,470), (147,14,18,479,14,442), (148,54,35,479,14,471), (149,9,15,477,14,471), (150,1,18,477,14,461), (151,35,45,474,14,465), (152,48,15,473,14,458),
    (153,43,36,472,14,455), (154,24,38,471,14,449), (155,72,42,471,14,460), (156,45,55,471,14,467), (157,77,45,470,14,456), (158,34,16,469,14,446), (159,6,40,469,14,459), (160,1,33,468,14,439),
    (161,75,9,467,14,449), (162,53,17,467,14,457), (163,63,41,467,14,453), (164,34,51,467,14,438), (165,15,14,466,14,438), (166,26,54,466,14,457), (167,7,8,465,14,455), (168,34,51,465,14,447),
    (169,67,53,463,14,440), (170,53,53,463,14,450), (171,10,8,462,14,437), (172,72,38,462,14,438), (173,66,12,461,14,438), (174,77,58,461,14,438), (175,16,32,459,14,445), (176,40,45,459,14,444),
    (177,10,12,458,14,442), (178,58,59,458,14,444), (179,34,10,457,14,441), (180,15,31,457,14,443), (181,30,65,457,14,444), (182,75,25,456,14,444), (183,7,30,456,14,439), (184,54,4,455,14,445),
    (185,53,48,455,14,441), (186,3,62,455,14,443), (187,45,5,452,14,435), (188,24,61,452,14,438), (189,46,34,451,14,434), (190,79,43,451,14,437), (191,11,48,451,14,428), (192,78,4,449,14,436),
    (193,10,16,448,14,436), (194,34,35,448,14,428), (195,72,39,448,14,432), (196,9,27,447,14,439), (197,26,61,447,14,435), (198,39,62,446,14,441), (199,15,18,445,14,425), (200,20,39,445,14,441),
    (201,28,26,444,14,428), (202,9,53,444,14,431), (203,4,23,443,14,430), (204,10,38,443,14,428), (205,9,44,443,14,433), (206,54,45,443,14,421), (207,66,24,442,14,437), (208,63,25,441,14,428),
    (209,77,48,441,14,428), (210,3,50,441,14,427), (211,64,24,439,14,430), (212,34,49,439,14,421), (213,48,64,439,14,412), (214,15,73,439,14,433), (215,3,3,438,14,426), (216,71,4,437,14,421),
    (217,59,30,437,14,421), (218,10,54,437,14,434), (219,27,42,436,14,425), (220,78,56,436,14,410), (221,64,63,436,14,424), (222,48,68,436,14,412), (223,17,16,435,14,417), (224,39,22,435,14,419),
    (225,37,26,435,14,412), (226,72,24,434,14,423), (227,18,42,434,14,420), (228,66,42,434,14,424), (229,20,62,434,14,427), (230,1,31,432,14,424), (231,43,53,432,14,418), (232,53,24,431,14,427),
    (233,10,6,430,14,422), (234,55,47,429,14,410), (235,18,71,428,14,413), (236,40,30,427,14,411), (237,17,34,427,14,418), (238,45,70,427,14,411), (239,9,21,426,14,411), (240,4,23,425,14,411),
    (241,72,44,425,14,419), (242,69,28,424,14,383), (243,68,2,423,14,415), (244,23,62,423,14,406), (245,61,31,422,14,411), (246,5,62,422,14,410), (247,46,71,421,14,403), (248,15,71,421,14,400),
    (249,17,48,420,14,398), (250,66,49,420,14,411), (251,5,76,420,14,414), (252,13,4,419,14,398), (253,46,26,419,14,410), (254,20,62,419,14,408), (255,69,42,418,14,404), (256,6,62,418,14,408),
    (257,7,3,416,14,394), (258,26,53,415,14,405), (259,7,80,415,14,379), (260,41,41,414,14,400), (261,56,65,414,14,406), (262,9,80,414,14,394), (263,56,15,413,14,405), (264,48,51,413,14,403),
    (265,56,4,412,14,393), (266,61,29,411,14,391), (267,72,65,411,14,399), (268,19,77,411,14,394), (269,11,17,410,14,382), (270,60,9,409,14,387), (271,62,20,409,14,404), (272,34,62,409,14,403),
    (273,80,35,408,14,384), (274,20,12,407,14,390), (275,77,21,407,14,385), (276,9,23,407,14,399), (277,73,79,407,14,382), (278,11,5,406,14,390), (279,24,80,406,14,389), (280,64,19,405,14,388),
    (281,44,58,405,14,390), (282,29,28,404,14,383), (283,57,9,403,14,381), (284,19,76,403,14,393), (285,11,16,402,14,377), (286,69,82,402,14,396), (287,3,14,401,14,398), (288,23,82,401,14,386),
    (289,72,86,401,14,387), (290,47,10,400,14,391), (291,69,18,400,14,390), (292,27,32,400,14,383), (293,37,33,400,14,386), (294,20,47,400,14,390), (295,67,53,400,14,391), (296,24,1,399,14,385),
    (297,21,4,399,14,388), (298,37,23,399,14,391), (299,47,60,398,14,385), (300,34,66,398,14,388), (301,16,71,398,14,374), (302,14,77,398,14,388), (303,55,77,398,14,391), (304,66,42,397,14,391),
    (305,54,47,397,14,383), (306,54,70,397,14,389), (307,34,3,396,14,382), (308,17,4,396,14,381), (309,42,23,395,14,380), (310,11,54,395,14,389), (311,63,83,395,14,384), (312,46,64,394,14,384),
    (313,3,71,394,14,375), (314,7,76,394,14,372), (315,67,4,393,14,378), (316,14,13,393,14,388), (317,53,4,392,14,375), (318,31,22,392,14,371), (319,71,36,392,14,381), (320,41,62,392,14,377),
    (321,67,65,392,14,358), (322,66,19,391,14,381), (323,70,46,391,14,381), (324,53,53,391,14,381), (325,51,43,390,14,379), (326,49,47,390,14,382), (327,12,77,390,14,376), (328,36,77,390,14,386),
    (329,51,2,389,14,379), (330,10,19,389,14,366), (331,43,37,388,14,374), (332,9,44,388,14,373), (333,64,2,387,14,381), (334,34,10,387,14,367), (335,6,50,387,14,358), (336,12,46,386,14,372),
    (337,54,14,385,14,372), (338,53,37,385,14,374), (339,9,12,384,14,357), (340,42,50,384,14,367), (341,38,54,384,14,360), (342,66,88,384,14,374), (343,14,15,383,14,366), (344,59,42,383,14,364),
    (345,48,26,382,14,364), (346,9,77,382,14,370), (347,55,34,381,14,373), (348,67,23,379,14,371), (349,2,46,379,14,347), (350,20,53,379,14,363), (351,18,65,379,14,352), (352,76,74,379,14,365),
    (353,51,76,379,14,373), (354,15,4,378,14,358), (355,54,91,378,14,360), (356,34,38,377,14,372), (357,47,53,377,14,349), (358,39,77,377,14,370), (359,10,91,377,14,351), (360,69,93,377,14,354),
    (361,3,9,376,14,359), (362,24,38,376,14,367), (363,72,42,376,14,354), (364,3,62,376,14,357), (365,1,75,376,14,360), (366,74,35,375,14,368), (367,52,47,375,14,349), (368,10,88,375,14,356),
    (369,69,8,374,14,363), (370,59,21,373,14,351), (371,41,65,373,14,364), (372,46,93,373,14,350), (373,54,93,373,14,361), (374,67,64,372,14,362), (375,27,16,371,14,355), (376,9,19,371,14,353),
    (377,1,32,371,14,360), (378,39,32,371,14,354), (379,61,65,371,14,359), (380,37,22,370,14,360), (381,9,37,370,14,356), (382,70,46,370,14,347), (383,53,47,370,14,362), (384,60,83,369,14,357),
    (385,55,84,369,14,359), (386,32,2,367,14,350), (387,36,16,366,14,353), (388,9,48,366,14,351), (389,11,54,366,14,355), (390,15,64,366,14,345), (391,29,12,365,14,360), (392,12,28,365,14,349),
    (393,35,21,364,14,356), (394,16,4,363,14,354), (395,66,50,363,14,348), (396,36,67,363,14,343), (397,47,95,363,14,356), (398,15,29,362,14,346), (399,53,48,362,14,347), (400,23,93,362,14,353),
    (401,78,34,361,14,352), (402,66,46,361,14,356), (403,24,54,361,14,349), (404,37,99,361,14,348), (405,31,1,360,14,343), (406,57,6,360,14,345), (407,66,25,360,14,327), (408,11,38,360,14,342),
    (409,45,40,360,14,351), (410,56,42,360,14,338), (411,19,62,360,14,342), (412,52,83,360,14,349), (413,59,88,360,14,344), (414,39,5,359,14,348), (415,43,34,359,14,350), (416,69,67,358,14,345),
    (417,14,1,357,14,340), (418,22,45,357,14,348), (419,64,58,357,14,346), (420,66,74,357,14,349), (421,63,90,357,14,340), (422,68,1,356,14,337), (423,63,20,356,14,339), (424,72,55,356,14,344),
    (425,28,82,356,14,346), (426,14,13,355,14,338), (427,69,19,355,14,326), (428,51,29,355,14,346), (429,14,44,355,14,347), (430,77,51,355,14,344), (431,19,38,354,14,340), (432,62,60,354,14,327),
    (433,74,93,354,14,347), (434,12,14,353,14,342), (435,35,66,353,14,343), (436,5,8,352,14,347), (437,12,31,352,14,333), (438,60,67,352,14,343), (439,34,71,352,14,340), (440,53,4,351,14,348),
    (441,34,45,351,14,341), (442,2,62,351,14,345), (443,70,17,350,14,335), (444,67,44,350,14,342), (445,72,74,350,14,340), (446,47,77,350,14,343), (447,51,47,349,14,334), (448,61,53,349,14,333),
    (449,28,94,349,14,332), (450,3,30,348,14,330), (451,78,10,345,14,333), (452,65,4,344,14,333), (453,11,82,344,14,337), (454,65,82,344,14,328), (455,64,46,343,14,325), (456,34,62,343,14,329),
    (457,60,1,342,14,333), (458,63,4,342,14,329), (459,66,7,342,14,333), (460,14,91,342,14,328), (461,16,32,341,14,332), (462,24,62,341,14,333), (463,57,82,341,14,329), (464,74,93,341,14,324),
    (465,3,66,340,14,316), (466,12,3,339,14,332), (467,7,45,339,14,332), (468,18,87,339,14,325), (469,14,14,338,14,314), (470,59,25,338,14,330), (471,23,39,338,14,311), (472,41,105,338,14,326),
    (473,64,20,337,14,310), (474,3,22,337,14,314), (475,46,93,337,14,313), (476,55,104,337,14,316), (477,17,47,336,14,307), (478,37,64,336,14,322), (479,6,100,336,14,321), (480,47,23,335,14,307),
    (481,3,31,335,14,323), (482,29,64,335,14,326), (483,32,19,334,14,321), (484,27,38,334,14,319), (485,77,78,334,14,316), (486,30,14,332,14,320), (487,67,2,331,14,313), (488,34,67,331,14,322),
    (489,73,93,331,14,313), (490,69,101,330,14,307), (491,74,23,329,14,299), (492,24,87,329,14,318), (493,57,21,328,14,308), (494,5,31,328,14,312), (495,59,53,328,14,312), (496,61,11,327,14,304),
    (497,28,30,327,14,306), (498,54,10,326,14,308), (499,14,100,326,14,309), (500,9,109,326,14,322), (501,51,25,324,14,301), (502,41,44,324,14,301), (503,9,75,324,14,310), (504,29,79,324,14,295),
    (505,13,105,324,14,307), (506,3,23,323,14,298), (507,7,75,323,14,310), (508,14,21,322,14,317), (509,54,34,321,14,300), (510,34,99,321,14,317), (511,5,5,320,14,302), (512,14,23,320,14,305),
    (513,70,42,320,14,313), (514,78,55,320,14,298), (515,9,95,320,14,294), (516,10,99,320,14,301), (517,16,99,320,14,299), (518,13,21,319,14,310), (519,41,32,319,14,313), (520,7,38,319,14,291),
    (521,9,27,318,14,305), (522,11,32,318,14,307), (523,7,64,318,14,312), (524,61,76,318,14,310), (525,51,87,318,14,297), (526,10,16,317,14,311), (527,74,43,317,14,311), (528,23,75,317,14,309),
    (529,42,77,317,14,306), (530,48,77,317,14,309), (531,3,114,317,14,313), (532,17,10,316,14,303), (533,16,64,316,14,305), (534,79,93,316,14,298), (535,10,22,315,14,313), (536,38,42,314,14,305),
    (537,49,57,314,14,309), (538,41,68,314,14,300), (539,3,95,314,14,304), (540,69,12,313,14,297), (541,7,80,313,14,286), (542,13,5,312,14,299), (543,29,27,312,14,297), (544,5,33,311,14,288),
    (545,59,53,311,14,287), (546,43,63,311,14,294), (547,26,13,310,14,296), (548,10,62,310,14,286), (549,73,93,310,14,283), (550,38,112,310,14,305), (551,1,118,310,14,300), (552,54,53,309,14,301),
    (553,72,103,309,14,299), (554,42,23,308,14,287), (555,63,38,308,14,291), (556,61,95,308,14,289), (557,4,104,308,14,290), (558,36,109,308,14,302), (559,53,25,307,14,285), (560,22,45,307,14,296),
    (561,41,53,307,14,286), (562,59,55,307,14,294), (563,4,62,307,14,286), (564,23,97,307,14,281), (565,11,10,306,14,286), (566,38,24,306,14,296), (567,61,58,306,14,289), (568,42,62,306,14,297),
    (569,37,89,306,14,288), (570,61,112,306,14,296), (571,14,90,305,14,291), (572,34,97,305,14,257), (573,43,26,304,14,289), (574,48,58,304,14,285), (575,61,59,304,14,282), (576,14,64,304,14,286),
    (577,13,41,303,14,276), (578,26,50,303,14,284), (579,62,78,303,14,292), (580,69,117,303,14,289), (581,9,8,302,14,298), (582,19,14,302,14,288), (583,23,21,302,14,289), (584,9,31,302,14,286),
    (585,66,63,302,14,293), (586,53,108,302,14,285), (587,66,29,301,14,282), (588,39,39,301,14,277), (589,40,28,300,14,279), (590,12,75,300,14,290), (591,42,112,300,14,294), (592,9,30,299,14,286),
    (593,47,51,299,14,285), (594,37,58,299,14,288), (595,66,80,299,14,296), (596,45,53,298,14,278), (597,28,93,298,14,269), (598,43,93,298,14,284), (599,11,118,298,14,288), (600,34,3,297,14,281),
    (601,71,25,297,14,285), (602,21,39,297,14,280), (603,64,61,297,14,291), (604,48,68,297,14,285), (605,65,68,297,14,273), (606,9,20,296,14,284), (607,53,24,295,14,283), (608,77,85,295,14,279),
    (609,63,97,295,14,275), (610,10,4,294,14,289), (611,1,45,294,14,284), (612,43,109,293,14,269), (613,7,25,292,14,276), (614,72,29,292,14,283), (615,61,61,292,14,277), (616,11,65,292,14,283),
    (617,24,3,291,14,270), (618,11,46,291,14,276), (619,21,82,291,14,266), (620,13,6,290,14,253), (621,36,116,290,14,267), (622,39,79,289,14,281), (623,3,38,288,14,271), (624,75,68,287,14,267),
    (625,54,74,287,14,272), (626,80,93,287,14,277), (627,7,104,287,14,257), (628,10,7,286,14,279), (629,14,29,286,14,278), (630,54,37,286,14,262), (631,42,96,286,14,273), (632,53,4,285,14,279),
    (633,51,25,285,14,263), (634,13,77,285,14,265), (635,9,118,285,14,276), (636,3,62,284,14,270), (637,10,91,284,14,267), (638,49,96,284,14,278), (639,20,36,283,14,240), (640,68,37,283,14,264),
    (641,23,95,283,14,270), (642,37,110,283,14,277), (643,66,120,283,14,280), (644,34,20,282,14,274), (645,2,28,282,14,274), (646,73,77,282,14,276), (647,67,11,281,14,258), (648,67,47,281,14,276),
    (649,11,49,281,14,269), (650,36,103,281,14,268), (651,42,25,280,14,272), (652,7,44,280,14,259), (653,38,59,280,14,267), (654,11,67,280,14,262), (655,72,73,280,14,276), (656,10,97,280,14,277),
    (657,47,109,280,14,260), (658,9,3,279,14,269), (659,13,92,279,14,270), (660,3,7,278,14,265), (661,45,13,278,14,270), (662,48,62,278,14,265), (663,70,70,278,14,260), (664,58,101,278,14,254),
    (665,70,4,277,14,263), (666,12,7,277,14,261), (667,13,37,277,14,267), (668,78,53,277,14,262), (669,39,73,277,14,263), (670,14,115,277,14,262), (671,45,11,276,14,268), (672,54,69,276,14,263),
    (673,9,94,276,14,265), (674,22,14,275,14,267), (675,72,24,275,14,262), (676,2,49,275,14,266), (677,15,67,275,14,271), (678,74,18,274,14,250), (679,43,34,274,14,269), (680,43,59,274,14,263),
    (681,75,59,274,14,263), (682,59,83,274,14,260), (683,80,86,274,14,261), (684,34,88,274,14,262), (685,48,43,273,14,263), (686,42,48,273,14,240), (687,9,105,273,14,246), (688,24,2,272,14,248),
    (689,55,42,272,14,267), (690,23,99,272,14,259), (691,9,8,271,14,261), (692,66,15,271,14,255), (693,24,44,271,14,262), (694,12,48,271,14,255), (695,46,93,271,14,262), (696,58,101,271,14,254),
    (697,24,13,270,14,258), (698,37,29,270,14,260), (699,46,36,270,14,255), (700,1,41,270,14,254), (701,1,66,270,14,263), (702,30,74,270,14,256), (703,23,77,270,14,250), (704,55,13,269,14,247),
    (705,66,19,269,14,252), (706,57,29,269,14,250), (707,27,90,269,14,259), (708,41,111,269,14,246), (709,29,113,269,14,255), (710,51,25,268,14,261), (711,13,82,268,14,259), (712,5,90,268,14,235),
    (713,24,124,268,14,259), (714,18,4,267,14,253), (715,46,34,267,14,247), (716,35,42,267,14,255), (717,7,85,267,14,257), (718,43,81,266,14,263), (719,14,92,266,14,256), (720,66,102,266,14,251),
    (721,53,20,265,14,242), (722,12,28,265,14,245), (723,9,42,265,14,253), (724,69,50,265,14,256), (725,44,62,265,14,254), (726,65,104,265,14,259), (727,11,16,264,14,245), (728,10,64,264,14,244),
    (729,27,87,264,14,245), (730,38,102,264,14,255), (731,36,34,263,14,235), (732,49,55,263,14,230), (733,54,87,263,14,256), (734,37,121,263,14,250), (735,10,4,262,14,252), (736,54,31,262,14,247),
    (737,58,52,262,14,249), (738,32,67,262,14,252), (739,54,111,262,14,252), (740,10,3,260,14,248), (741,34,28,260,14,249), (742,20,35,260,14,247), (743,46,56,260,14,245), (744,52,61,260,14,254),
    (745,7,62,260,14,238), (746,11,107,260,14,234), (747,43,26,259,14,244), (748,38,39,259,14,251), (749,30,120,259,14,246), (750,61,15,258,14,241), (751,66,17,258,14,243), (752,52,25,258,14,251),
    (753,3,54,258,14,250), (754,29,56,258,14,239), (755,20,11,257,14,251), (756,9,13,257,14,245), (757,9,44,257,14,245), (758,68,60,257,14,243), (759,30,104,257,14,245), (760,54,115,256,14,248),
    (761,34,122,256,14,238), (762,10,24,255,14,247), (763,34,27,255,14,247), (764,72,41,255,14,238), (765,75,77,255,14,231), (766,49,104,255,14,248), (767,29,124,255,14,246), (768,9,30,254,14,246),
    (769,13,57,254,14,238), (770,34,65,254,14,244), (771,52,4,253,14,233), (772,57,18,253,14,239), (773,66,22,253,14,246), (774,23,54,253,14,238), (775,65,113,253,14,247), (776,54,117,253,14,232),
    (777,37,9,252,14,237), (778,14,14,252,14,237), (779,37,45,252,14,247), (780,31,51,252,14,241), (781,4,85,252,14,234), (782,70,101,252,14,239), (783,66,44,251,14,233), (784,44,49,251,14,223),
    (785,35,37,250,14,233), (786,34,62,250,14,238), (787,79,79,250,14,245), (788,22,108,250,14,244), (789,39,113,250,14,231), (790,6,9,249,14,233), (791,71,23,249,14,241), (792,61,49,249,14,227),
    (793,9,75,249,14,239), (794,39,100,249,14,237), (795,48,36,248,14,230), (796,59,50,248,14,239), (797,64,82,248,14,238), (798,39,82,248,14,226), (799,20,105,248,14,224), (800,30,34,247,14,227),
    (801,21,36,247,14,227), (802,1,62,247,14,242), (803,38,95,247,14,225), (804,1,95,247,14,233), (805,54,106,246,14,235), (806,61,32,245,14,222), (807,71,51,245,14,226), (808,57,56,245,14,231),
    (809,23,67,245,14,222), (810,11,75,245,14,234), (811,24,77,245,14,218), (812,41,4,244,14,230), (813,12,7,244,14,228), (814,16,48,244,14,237), (815,54,10,243,14,227), (816,23,77,243,14,230),
    (817,2,90,243,14,240), (818,35,95,243,14,232), (819,1,23,242,14,230), (820,2,32,242,14,230), (821,43,81,242,14,228), (822,48,86,242,14,238), (823,38,6,241,14,217), (824,43,28,241,14,231),
    (825,22,41,241,14,230), (826,52,46,241,14,226), (827,53,46,241,14,230), (828,66,78,241,14,227), (829,78,86,241,14,226), (830,1,105,241,14,236), (831,38,114,241,14,226), (832,36,127,241,14,216),
    (833,9,11,240,14,225), (834,15,14,240,14,227), (835,9,32,240,14,232), (836,53,82,240,14,201), (837,36,105,240,14,217), (838,23,109,240,14,229), (839,4,129,240,14,234), (840,59,6,239,14,224),
    (841,51,10,239,14,230), (842,6,21,239,14,220), (843,19,54,239,14,231), (844,65,70,239,14,211), (845,48,93,239,14,233), (846,31,107,239,14,232), (847,10,127,239,14,221), (848,41,18,238,14,227),
    (849,42,65,238,14,214), (850,15,117,238,14,228), (851,24,129,238,14,225), (852,55,23,237,14,224), (853,10,77,237,14,229), (854,61,93,237,14,229), (855,35,88,236,14,221), (856,75,14,235,14,231),
    (857,12,67,235,14,210), (858,37,96,235,14,224), (859,24,127,235,14,211), (860,34,4,234,14,227), (861,72,12,234,14,225), (862,71,50,234,14,214), (863,76,82,234,14,219), (864,72,75,233,14,211),
    (865,11,18,232,14,218), (866,24,42,232,14,214), (867,67,45,232,14,222), (868,11,48,232,14,217), (869,34,51,232,14,206), (870,37,80,232,14,225), (871,49,93,232,14,222), (872,11,129,232,14,217),
    (873,52,29,231,14,224), (874,20,30,231,14,223), (875,31,13,230,14,218), (876,15,46,230,14,216), (877,9,54,230,14,203), (878,54,60,230,14,218), (879,6,62,230,14,219), (880,11,127,230,14,217),
    (881,37,128,230,14,219), (882,6,39,229,14,221), (883,20,71,229,14,213), (884,51,87,229,14,215), (885,12,92,229,14,219), (886,3,95,229,14,198), (887,43,96,229,14,207), (888,68,106,229,14,219),
    (889,9,111,229,14,213), (890,13,127,229,14,218), (891,1,27,228,14,205), (892,37,33,228,14,225), (893,45,34,228,14,205), (894,72,52,228,14,216), (895,1,65,228,14,207), (896,69,87,228,14,221),
    (897,69,105,228,14,213), (898,74,127,228,14,214), (899,53,127,228,14,222), (900,52,8,227,14,213);
INSERT INTO #SeedTx VALUES
    (901,3,9,227,14,202), (902,14,10,227,14,214), (903,54,70,227,14,216), (904,42,83,227,14,221), (905,48,125,227,14,203), (906,38,129,227,14,213), (907,35,12,226,14,210), (908,61,12,226,14,222),
    (909,47,58,226,14,220), (910,2,62,226,14,204), (911,7,127,226,14,215), (912,53,36,225,14,208), (913,1,63,225,14,204), (914,1,104,225,14,209), (915,52,149,225,14,213), (916,66,14,224,14,216),
    (917,46,14,224,14,217), (918,66,36,224,14,207), (919,77,88,224,14,213), (920,55,149,224,14,219), (921,37,26,223,14,208), (922,59,63,223,14,187), (923,72,127,223,14,214), (924,44,157,223,14,212),
    (925,78,40,222,14,206), (926,60,86,222,14,207), (927,73,99,222,14,209), (928,46,101,222,14,211), (929,71,107,222,14,216), (930,13,127,222,14,209), (931,9,1,221,14,219), (932,80,56,221,14,216),
    (933,44,90,221,14,211), (934,37,93,221,14,208), (935,69,115,221,14,212), (936,29,122,221,14,215), (937,63,127,221,14,214), (938,36,145,221,14,207), (939,66,10,220,14,205), (940,66,19,220,14,214),
    (941,62,30,220,14,189), (942,60,64,220,14,212), (943,62,67,220,14,199), (944,70,93,220,14,202), (945,53,120,220,14,209), (946,69,127,220,14,209), (947,66,59,219,14,209), (948,20,62,219,14,208),
    (949,78,62,219,14,209), (950,67,98,219,14,192), (951,49,125,219,14,210), (952,45,11,218,14,200), (953,45,34,218,14,198), (954,47,41,218,14,204), (955,18,55,218,14,205), (956,10,90,218,14,207),
    (957,45,107,218,14,208), (958,59,127,218,14,207), (959,3,127,218,14,210), (960,70,127,218,14,171), (961,30,32,217,14,204), (962,32,78,217,14,203), (963,23,93,217,14,199), (964,13,93,217,14,202),
    (965,9,122,217,14,192), (966,48,122,217,14,202), (967,67,14,216,14,212), (968,70,61,216,14,197), (969,39,121,216,14,205), (970,52,4,215,14,198), (971,15,94,215,14,197), (972,7,127,215,14,205),
    (973,3,145,215,14,196), (974,13,74,214,14,196), (975,66,127,214,14,209), (976,9,127,214,14,201), (977,39,129,214,14,201), (978,69,4,213,14,193), (979,79,8,213,14,202), (980,11,102,213,14,193),
    (981,34,104,213,14,202), (982,68,123,213,14,190), (983,69,130,213,14,189), (984,6,5,212,14,207), (985,49,11,212,14,202), (986,51,27,212,14,203), (987,15,94,212,14,195), (988,75,98,212,14,188),
    (989,77,116,212,14,194), (990,24,129,212,14,192), (991,44,62,211,14,198), (992,3,65,211,14,198), (993,71,73,211,14,199), (994,29,81,211,14,201), (995,52,99,211,14,196), (996,60,15,210,14,185),
    (997,6,23,210,14,206), (998,47,43,210,14,162), (999,12,80,210,14,172), (1000,28,93,210,14,188), (1001,66,94,210,14,192), (1002,53,129,210,14,198), (1003,49,26,209,14,206), (1004,36,32,209,14,188),
    (1005,44,86,209,14,191), (1006,54,127,209,14,200), (1007,5,127,209,14,194), (1008,66,15,208,14,197), (1009,54,41,208,14,183), (1010,31,56,208,14,188), (1011,19,58,208,14,201), (1012,1,62,208,14,196),
    (1013,55,67,208,14,198), (1014,5,77,208,14,184), (1015,74,93,208,14,192), (1016,67,101,208,14,195), (1017,66,64,207,14,196), (1018,13,10,206,14,197), (1019,47,51,206,14,186), (1020,11,63,206,14,190),
    (1021,63,64,206,14,199), (1022,9,82,206,14,190), (1023,58,13,205,14,173), (1024,11,47,205,14,195), (1025,58,48,205,14,192), (1026,37,65,205,14,195), (1027,24,91,205,14,184), (1028,42,96,205,14,186),
    (1029,13,123,205,14,199), (1030,57,19,204,14,195), (1031,60,37,204,14,189), (1032,10,48,204,14,194), (1033,2,21,203,14,198), (1034,56,40,203,14,196), (1035,43,54,203,14,189), (1036,24,127,203,14,194),
    (1037,66,127,203,14,186), (1038,29,127,203,14,179), (1039,10,127,203,14,190), (1040,11,1,202,14,186), (1041,78,7,202,14,190), (1042,11,8,202,14,187), (1043,11,16,202,14,185), (1044,31,18,202,14,164),
    (1045,3,77,202,14,193), (1046,10,105,202,14,197), (1047,3,110,202,14,194), (1048,10,115,202,14,183), (1049,43,129,202,14,180), (1050,14,30,201,14,194), (1051,20,37,201,14,192), (1052,68,48,201,14,189),
    (1053,66,59,201,14,187), (1054,10,60,201,14,180), (1055,9,65,201,14,179), (1056,24,10,200,14,195), (1057,3,15,200,14,182), (1058,14,23,200,14,186), (1059,11,44,200,14,176), (1060,19,50,200,14,160),
    (1061,34,108,200,14,185), (1062,72,115,200,14,181), (1063,74,136,200,14,186), (1064,30,91,199,14,192), (1065,43,101,199,14,191), (1066,9,121,199,14,167), (1067,20,8,198,14,182), (1068,26,26,198,14,172),
    (1069,36,45,198,14,190), (1070,61,64,198,14,189), (1071,29,70,198,14,187), (1072,53,87,198,14,187), (1073,38,123,198,14,177), (1074,11,14,197,14,191), (1075,61,21,197,14,186), (1076,34,28,197,14,160),
    (1077,3,85,197,14,170), (1078,51,106,197,14,184), (1079,78,136,197,14,192), (1080,7,39,196,14,182), (1081,75,118,196,14,177), (1082,11,45,195,14,186), (1083,39,124,195,14,151), (1084,10,14,194,14,186),
    (1085,24,27,194,14,187), (1086,15,60,194,14,173), (1087,41,60,194,14,184), (1088,51,6,193,14,171), (1089,72,7,193,14,163), (1090,29,26,193,14,170), (1091,76,68,193,14,182), (1092,55,99,193,14,169),
    (1093,54,101,193,14,183), (1094,71,7,192,14,176), (1095,80,46,192,14,176), (1096,2,48,192,14,179), (1097,55,99,192,14,166), (1098,71,24,191,14,169), (1099,38,36,191,14,172), (1100,18,121,191,14,184),
    (1101,34,17,190,14,177), (1102,53,25,190,14,178), (1103,71,94,190,14,178), (1104,54,2,189,14,182), (1105,53,18,189,14,176), (1106,12,45,189,14,171), (1107,29,55,189,14,171), (1108,13,45,188,14,175),
    (1109,7,45,188,14,179), (1110,60,52,188,14,178), (1111,72,17,187,14,181), (1112,35,23,187,14,180), (1113,57,67,187,14,173), (1114,54,103,187,14,164), (1115,22,111,187,14,168), (1116,24,119,187,14,160),
    (1117,26,122,187,14,171), (1118,52,31,186,14,166), (1119,70,101,186,14,178), (1120,66,19,185,14,161), (1121,15,25,185,14,180), (1122,4,40,185,14,176), (1123,52,49,185,14,164), (1124,78,73,185,14,175),
    (1125,72,103,185,14,164), (1126,76,122,185,14,158), (1127,1,128,185,14,180), (1128,9,120,184,14,172), (1129,19,135,184,14,169), (1130,61,20,183,14,163), (1131,44,55,183,14,176), (1132,34,94,183,14,168),
    (1133,78,34,182,14,161), (1134,41,85,181,14,166), (1135,21,113,181,14,154), (1136,57,123,181,14,175), (1137,54,136,181,14,168), (1138,76,26,179,14,159), (1139,43,56,179,14,171), (1140,6,64,179,14,153),
    (1141,59,74,179,14,163), (1142,53,92,179,14,162), (1143,7,1,178,14,162), (1144,9,60,178,14,156), (1145,23,64,178,14,167), (1146,54,25,177,14,172), (1147,11,73,177,14,167), (1148,10,123,177,14,167),
    (1149,28,125,177,14,157), (1150,66,14,176,14,165), (1151,77,26,176,14,163), (1152,16,28,176,14,158), (1153,26,34,176,14,156), (1154,10,59,176,14,163), (1155,70,73,176,14,164), (1156,70,118,176,14,161),
    (1157,16,22,175,14,148), (1158,42,34,175,14,153), (1159,47,45,175,14,167), (1160,63,83,175,14,162), (1161,59,69,174,14,161), (1162,9,27,173,14,158), (1163,45,51,173,14,165), (1164,37,63,173,14,162),
    (1165,19,69,173,14,151), (1166,22,26,172,14,166), (1167,13,57,172,14,162), (1168,40,64,172,14,154), (1169,2,99,171,14,164), (1170,66,115,171,14,153), (1171,67,117,171,14,158), (1172,34,122,171,14,163),
    (1173,75,122,171,14,157), (1174,75,70,170,14,154), (1175,72,99,170,14,150), (1176,21,12,169,14,158), (1177,13,32,169,14,148), (1178,13,32,169,14,163), (1179,67,84,168,14,151), (1180,27,69,167,14,154),
    (1181,1,92,167,14,163), (1182,11,97,167,14,143), (1183,1,110,167,14,156), (1184,75,136,167,14,159), (1185,9,25,166,14,151), (1186,9,25,166,14,151), (1187,41,34,166,14,147), (1188,27,34,166,14,157),
    (1189,58,80,166,14,145), (1190,68,133,166,14,156), (1191,77,70,165,14,157), (1192,72,7,164,14,157), (1193,7,23,164,14,141), (1194,1,23,164,14,153), (1195,18,59,164,14,152), (1196,54,107,164,14,149),
    (1197,34,96,163,14,159), (1198,51,131,163,14,154), (1199,79,9,162,14,151), (1200,57,18,162,14,141), (1201,3,25,162,14,138), (1202,65,26,162,14,141), (1203,22,100,162,14,150), (1204,54,116,162,14,151),
    (1205,68,133,162,14,157), (1206,42,3,161,14,148), (1207,56,30,161,14,144), (1208,19,107,161,14,151), (1209,24,113,161,14,156), (1210,7,40,160,14,147), (1211,34,57,160,14,138), (1212,62,14,159,14,147),
    (1213,10,27,159,14,149), (1214,60,27,159,14,147), (1215,30,91,159,14,148), (1216,43,134,159,14,134), (1217,54,21,158,14,149), (1218,43,69,158,14,142), (1219,10,102,158,14,137), (1220,14,112,158,14,143),
    (1221,13,120,157,14,135), (1222,17,59,156,14,148), (1223,5,96,155,14,139), (1224,39,114,155,14,136), (1225,68,131,155,14,142), (1226,13,64,154,14,133), (1227,10,72,154,14,128), (1228,66,122,154,14,150),
    (1229,11,16,153,14,129), (1230,43,43,153,14,135), (1231,32,34,152,14,143), (1232,45,43,152,14,133), (1233,57,77,152,14,142), (1234,54,84,152,14,137), (1235,78,90,152,14,134), (1236,9,128,152,14,125),
    (1237,15,14,151,14,139), (1238,46,67,150,14,143), (1239,41,135,150,14,132), (1240,10,12,149,14,142), (1241,51,88,149,14,128), (1242,59,118,149,14,111), (1243,7,13,148,14,136), (1244,28,56,148,14,120),
    (1245,60,72,148,14,134), (1246,10,75,148,14,135), (1247,24,96,148,14,134), (1248,34,87,147,14,135), (1249,53,116,147,14,129), (1250,7,40,146,14,136), (1251,54,49,146,14,134), (1252,57,67,146,14,135),
    (1253,51,84,146,14,131), (1254,17,52,145,14,125), (1255,47,76,145,14,110), (1256,53,94,145,14,127), (1257,40,121,145,14,127), (1258,11,130,145,14,117), (1259,18,7,144,14,122), (1260,61,46,144,14,140),
    (1261,4,39,143,14,130), (1262,34,46,143,14,131), (1263,56,59,143,14,130), (1264,5,64,143,14,125), (1265,59,11,142,14,130), (1266,38,45,142,14,136), (1267,11,76,142,14,136), (1268,52,78,142,14,126),
    (1269,5,89,142,14,128), (1270,39,91,142,14,132), (1271,12,103,142,14,137), (1272,15,107,142,14,135), (1273,14,116,142,14,137), (1274,14,123,142,14,125), (1275,24,134,142,14,135), (1276,10,11,141,14,135),
    (1277,9,77,141,14,128), (1278,28,121,141,14,128), (1279,66,46,140,14,132), (1280,12,63,140,14,118), (1281,6,6,139,14,126), (1282,32,54,139,14,124), (1283,74,57,138,14,125), (1284,7,77,138,14,123),
    (1285,18,99,138,14,122), (1286,9,8,137,14,95), (1287,37,106,137,14,132), (1288,54,8,135,14,111), (1289,18,52,135,14,121), (1290,55,75,135,14,112), (1291,34,140,135,14,127), (1292,12,63,133,14,117),
    (1293,59,90,133,14,115), (1294,53,108,133,14,116), (1295,13,110,133,14,112), (1296,59,53,132,14,122), (1297,67,139,132,14,102), (1298,11,23,131,14,122), (1299,46,69,131,14,113), (1300,18,132,131,14,115),
    (1301,70,137,131,14,121), (1302,4,8,130,14,121), (1303,58,67,130,14,109), (1304,24,90,130,14,123), (1305,52,122,130,14,113), (1306,4,125,130,14,109), (1307,34,98,129,14,115), (1308,1,105,129,14,126),
    (1309,66,111,129,14,111), (1310,42,112,128,14,114), (1311,12,115,128,14,97), (1312,34,124,128,14,121), (1313,60,126,127,14,121), (1314,3,137,127,14,113), (1315,69,14,126,14,113), (1316,65,53,126,14,109),
    (1317,68,120,126,14,114), (1318,4,1,125,14,115), (1319,39,67,125,14,111), (1320,17,9,124,14,112), (1321,41,23,124,14,118), (1322,34,33,124,14,81), (1323,5,66,124,14,115), (1324,24,79,124,14,96),
    (1325,10,92,124,14,100), (1326,56,32,123,14,109), (1327,66,77,123,14,106), (1328,59,90,123,14,115), (1329,51,90,123,14,105), (1330,37,115,123,14,111), (1331,20,3,122,14,108), (1332,48,21,122,14,96),
    (1333,61,101,122,14,88), (1334,15,32,121,14,104), (1335,47,53,121,14,104), (1336,9,80,121,14,101), (1337,36,85,121,14,103), (1338,19,21,120,14,114), (1339,18,53,120,14,113), (1340,3,57,120,14,108),
    (1341,66,67,120,14,106), (1342,15,108,120,14,110), (1343,1,120,120,14,112), (1344,48,11,119,14,114), (1345,52,67,119,14,101), (1346,22,135,119,14,102), (1347,34,141,119,14,77), (1348,9,40,118,14,93),
    (1349,51,43,118,14,108), (1350,9,64,118,14,103), (1351,62,113,118,14,103), (1352,7,130,118,14,78), (1353,54,133,118,14,112), (1354,39,23,117,14,109), (1355,49,26,117,14,98), (1356,43,34,117,14,102),
    (1357,4,101,117,14,98), (1358,42,22,116,14,109), (1359,76,43,116,14,103), (1360,13,128,116,14,106), (1361,69,130,116,14,101), (1362,27,134,116,14,101), (1363,22,119,115,14,101), (1364,1,27,114,14,97),
    (1365,51,35,114,14,107), (1366,43,85,114,14,98), (1367,43,98,114,14,111), (1368,1,121,114,14,102), (1369,55,144,114,14,108), (1370,42,5,113,14,101), (1371,55,72,113,14,97), (1372,7,13,112,14,91),
    (1373,9,64,112,14,102), (1374,75,90,112,14,88), (1375,11,90,112,14,90), (1376,34,41,111,14,104), (1377,47,56,111,14,84), (1378,24,126,111,14,104), (1379,37,26,110,14,99), (1380,48,37,110,14,91),
    (1381,47,58,110,14,98), (1382,23,72,110,14,97), (1383,54,88,110,14,97), (1384,12,100,110,14,103), (1385,11,52,109,14,97), (1386,7,110,109,14,103), (1387,45,134,109,14,89), (1388,35,143,109,14,86),
    (1389,53,78,108,14,73), (1390,77,79,108,14,94), (1391,69,87,108,14,99), (1392,14,64,107,14,81), (1393,48,79,107,14,95), (1394,71,90,107,14,94), (1395,14,121,107,14,92), (1396,54,32,106,14,98),
    (1397,6,30,105,14,90), (1398,40,142,105,14,98), (1399,65,36,104,14,80), (1400,43,53,104,14,92), (1401,66,101,104,14,83), (1402,37,128,104,14,70), (1403,26,128,104,14,83), (1404,78,55,103,14,84),
    (1405,54,116,103,14,85), (1406,61,26,102,14,80), (1407,14,25,101,14,91), (1408,10,50,101,14,90), (1409,20,130,101,14,93), (1410,53,131,101,14,91), (1411,53,139,101,14,74), (1412,16,23,100,14,91),
    (1413,48,26,100,14,91), (1414,34,39,100,14,72), (1415,1,40,100,14,95), (1416,1,67,100,14,76), (1417,39,71,100,14,76), (1418,30,91,100,14,67), (1419,52,99,100,14,87), (1420,15,7,99,14,95),
    (1421,2,63,99,14,71), (1422,53,72,99,14,75), (1423,22,1,98,14,77), (1424,37,39,98,14,77), (1425,11,48,98,14,88), (1426,53,78,98,14,84), (1427,37,116,98,14,80), (1428,54,32,97,14,70),
    (1429,7,87,97,14,86), (1430,1,88,97,14,82), (1431,60,36,96,14,71), (1432,1,57,96,14,81), (1433,60,80,96,14,91), (1434,1,110,96,14,82), (1435,65,50,95,14,88), (1436,66,59,95,14,88),
    (1437,74,81,95,14,81), (1438,70,11,94,14,73), (1439,37,101,94,14,76), (1440,36,132,94,14,81), (1441,62,142,94,14,82), (1442,13,41,93,14,83), (1443,37,64,93,14,68), (1444,29,75,93,14,90),
    (1445,5,107,93,14,83), (1446,3,7,92,14,65), (1447,37,57,92,14,74), (1448,54,60,92,14,72), (1449,23,63,92,14,82), (1450,6,94,92,14,82), (1451,54,103,92,14,79), (1452,7,133,92,14,80),
    (1453,7,12,91,14,85), (1454,80,28,91,14,64), (1455,9,50,91,14,76), (1456,10,64,91,14,73), (1457,51,84,91,14,63), (1458,1,102,91,14,68), (1459,27,125,91,14,79), (1460,27,131,91,14,87),
    (1461,10,24,90,14,80), (1462,19,51,90,14,87), (1463,36,115,90,14,68), (1464,26,116,90,14,74), (1465,28,119,90,14,44), (1466,17,143,90,14,69), (1467,78,34,89,14,71), (1468,11,60,89,14,77),
    (1469,49,87,89,14,69), (1470,51,102,89,14,76), (1471,1,109,89,14,70), (1472,19,25,88,14,79), (1473,67,128,88,14,77), (1474,24,133,88,14,72), (1475,45,30,87,14,52), (1476,23,77,87,14,46),
    (1477,71,87,87,14,78), (1478,69,64,86,14,73), (1479,7,73,86,14,76), (1480,45,98,86,14,74), (1481,7,111,86,14,73), (1482,72,134,86,14,67), (1483,69,6,85,14,75), (1484,7,45,85,14,78),
    (1485,46,106,85,14,65), (1486,27,124,85,14,73), (1487,14,139,85,14,73), (1488,72,63,84,14,73), (1489,14,142,84,14,65), (1490,7,19,83,14,75), (1491,19,25,83,14,50), (1492,39,52,83,14,73),
    (1493,66,67,83,14,65), (1494,22,76,82,14,63), (1495,6,92,82,14,59), (1496,11,16,81,14,76), (1497,53,35,81,14,63), (1498,70,78,81,14,74), (1499,16,33,80,14,71), (1500,1,43,80,14,68),
    (1501,72,48,80,14,66), (1502,3,5,79,14,67), (1503,1,21,79,14,75), (1504,43,34,79,14,66), (1505,17,53,79,14,60), (1506,24,76,79,14,71), (1507,18,132,79,14,65), (1508,24,7,78,14,57),
    (1509,77,26,78,14,72), (1510,10,45,78,14,66), (1511,36,51,78,14,73), (1512,24,96,78,14,57), (1513,14,143,78,14,66), (1514,51,53,77,14,53), (1515,32,53,77,14,64), (1516,40,77,77,14,63),
    (1517,1,96,77,14,70), (1518,35,110,77,14,68), (1519,15,91,76,14,62), (1520,15,92,76,14,55), (1521,21,1,75,14,66), (1522,72,8,75,14,69), (1523,1,64,75,14,62), (1524,23,75,75,14,63),
    (1525,4,94,75,14,57), (1526,47,117,75,14,65), (1527,14,19,74,14,50), (1528,16,77,74,14,48), (1529,3,39,73,14,69), (1530,37,57,73,14,59), (1531,9,75,73,14,51), (1532,34,116,73,14,49),
    (1533,53,136,73,14,58), (1534,21,143,73,14,62), (1535,64,6,72,14,50), (1536,42,12,72,14,54), (1537,59,35,72,14,45), (1538,41,39,72,14,59), (1539,79,52,72,14,61), (1540,52,60,72,14,61),
    (1541,53,76,72,14,61), (1542,72,76,72,14,59), (1543,29,120,72,14,58), (1544,63,30,71,14,50), (1545,48,122,71,14,56), (1546,36,57,70,14,60), (1547,48,98,70,14,63), (1548,69,52,69,14,59),
    (1549,15,52,69,14,52), (1550,34,91,69,14,45), (1551,44,126,69,14,55), (1552,10,76,68,14,49), (1553,12,77,68,14,57), (1554,46,122,68,14,52), (1555,45,28,67,14,42), (1556,1,76,67,14,56),
    (1557,24,2,66,14,49), (1558,41,121,66,14,50), (1559,69,138,66,14,62), (1560,37,34,65,14,56), (1561,9,110,65,14,54), (1562,18,121,65,14,54), (1563,7,131,65,14,49), (1564,60,137,65,14,44),
    (1565,9,14,64,14,46), (1566,46,64,64,14,52), (1567,26,67,64,14,45), (1568,43,69,64,14,42), (1569,64,81,64,14,51), (1570,5,89,64,14,57), (1571,12,110,64,14,40), (1572,22,110,64,14,54),
    (1573,80,126,64,14,46), (1574,73,2,63,14,52), (1575,51,2,63,14,52), (1576,24,40,63,14,55), (1577,34,72,63,14,39), (1578,35,100,63,14,48), (1579,44,106,63,14,42), (1580,71,22,62,14,55),
    (1581,22,91,62,14,43), (1582,80,133,62,14,48), (1583,9,14,61,14,36), (1584,9,28,61,14,49), (1585,66,80,61,14,49), (1586,46,121,61,14,37), (1587,53,123,61,14,57), (1588,41,45,60,14,58),
    (1589,3,51,60,14,40), (1590,29,81,60,14,45), (1591,66,117,60,14,46), (1592,3,21,59,14,49), (1593,23,33,59,14,32), (1594,22,57,59,14,46), (1595,39,71,59,14,37), (1596,57,131,59,14,40),
    (1597,52,6,58,14,45), (1598,19,105,58,14,46), (1599,54,88,57,14,48), (1600,69,90,57,14,34), (1601,36,100,57,14,41), (1602,10,125,57,14,40), (1603,28,134,57,14,44), (1604,41,19,56,14,46),
    (1605,10,21,56,14,40), (1606,24,45,56,14,40), (1607,9,53,56,14,43), (1608,53,101,56,14,44), (1609,1,118,56,14,40), (1610,52,143,56,14,38), (1611,74,27,55,14,45), (1612,19,55,55,14,45),
    (1613,28,56,55,14,46), (1614,37,77,55,14,45), (1615,9,13,54,14,36), (1616,43,43,54,14,41), (1617,60,63,54,14,35), (1618,24,96,54,14,51), (1619,62,116,54,14,32), (1620,52,138,54,14,18),
    (1621,61,46,53,14,40), (1622,36,66,53,14,43), (1623,76,113,53,14,39), (1624,74,122,53,14,35), (1625,42,122,53,14,35), (1626,60,14,52,14,50), (1627,3,90,52,14,38), (1628,26,34,51,14,38),
    (1629,46,34,51,14,35), (1630,43,67,51,14,42), (1631,28,69,51,14,42), (1632,13,91,51,14,37), (1633,14,94,51,14,40), (1634,7,96,51,14,44), (1635,30,122,51,14,37), (1636,69,131,51,14,42),
    (1637,66,139,51,14,29), (1638,1,3,50,14,31), (1639,24,40,50,14,17), (1640,34,77,50,14,29), (1641,75,121,50,14,43), (1642,3,19,49,14,35), (1643,24,23,49,14,6), (1644,56,27,49,14,36),
    (1645,78,97,49,14,20), (1646,74,125,49,14,44), (1647,9,14,48,14,32), (1648,37,84,48,14,40), (1649,70,120,48,14,37), (1650,49,14,47,14,30), (1651,20,141,47,14,31), (1652,37,135,46,14,24),
    (1653,31,12,45,14,NULL), (1654,70,61,45,14,NULL), (1655,54,69,45,14,27), (1656,6,89,45,14,35), (1657,53,109,45,14,33), (1658,37,8,44,14,30), (1659,72,12,44,14,21), (1660,3,143,44,14,22),
    (1661,30,67,43,14,32), (1662,14,73,43,14,18), (1663,12,91,42,14,31), (1664,34,110,42,14,31), (1665,73,69,41,14,21), (1666,29,69,41,14,25), (1667,20,77,41,14,22), (1668,14,110,41,14,16),
    (1669,72,111,41,14,27), (1670,79,136,41,14,34), (1671,45,144,41,14,29), (1672,34,7,40,14,NULL), (1673,56,91,40,14,29), (1674,67,125,40,14,1), (1675,69,99,39,14,30), (1676,5,7,38,14,22),
    (1677,3,76,38,14,27), (1678,43,91,38,14,NULL), (1679,31,101,38,14,25), (1680,15,143,38,14,21), (1681,47,69,37,14,25), (1682,78,89,37,14,23), (1683,27,122,37,14,26), (1684,72,7,36,14,15),
    (1685,51,70,36,14,20), (1686,64,90,36,14,28), (1687,18,105,36,14,29), (1688,37,105,36,14,14), (1689,47,34,35,14,11), (1690,64,64,34,14,8), (1691,15,76,34,14,21), (1692,69,14,33,14,25),
    (1693,18,16,33,14,21), (1694,9,22,33,14,14), (1695,35,73,33,14,17), (1696,12,137,33,14,12), (1697,65,53,32,14,21), (1698,72,61,32,14,19), (1699,2,100,32,14,13), (1700,32,122,32,14,24),
    (1701,10,134,32,14,18), (1702,14,152,32,14,22), (1703,69,31,31,14,13), (1704,63,61,31,14,17), (1705,69,99,31,14,16), (1706,1,141,31,14,19), (1707,69,142,31,14,12), (1708,34,30,30,14,20),
    (1709,49,107,30,14,15), (1710,7,119,30,14,20), (1711,59,124,30,14,12), (1712,70,7,29,14,18), (1713,43,17,29,14,18), (1714,9,32,29,14,NULL), (1715,60,73,29,14,23), (1716,55,139,29,14,10),
    (1717,43,20,28,14,8), (1718,45,34,28,14,NULL), (1719,43,55,28,14,19), (1720,40,67,28,14,20), (1721,45,69,28,14,14), (1722,3,23,27,14,16), (1723,14,88,27,14,18), (1724,49,133,27,14,19),
    (1725,16,154,27,14,10), (1726,1,13,26,14,18), (1727,54,86,26,14,15), (1728,34,154,26,14,16), (1729,42,30,25,14,15), (1730,3,31,25,14,16), (1731,34,41,25,14,11), (1732,31,69,25,14,NULL),
    (1733,17,94,25,14,4), (1734,11,100,25,14,6), (1735,4,107,25,14,16), (1736,38,120,25,14,11), (1737,48,136,25,14,NULL), (1738,11,143,25,14,1), (1739,7,132,24,14,3), (1740,59,6,23,14,13),
    (1741,71,77,23,14,12), (1742,53,108,23,14,8), (1743,24,52,22,14,12), (1744,11,100,22,14,16), (1745,38,124,22,14,18), (1746,72,154,22,14,NULL), (1747,15,14,21,14,0), (1748,13,14,21,14,NULL),
    (1749,14,64,21,14,11), (1750,19,68,21,14,7), (1751,29,92,21,14,3), (1752,18,124,21,14,14), (1753,77,133,21,14,NULL), (1754,28,140,21,14,14), (1755,43,25,20,14,8), (1756,41,39,20,14,10),
    (1757,42,67,20,14,7), (1758,7,77,20,14,5), (1759,72,81,20,14,NULL), (1760,63,84,20,14,2), (1761,71,87,20,14,10), (1762,34,89,20,14,NULL), (1763,45,110,20,14,9), (1764,12,19,19,14,0),
    (1765,73,51,19,14,5), (1766,38,64,19,14,NULL), (1767,24,77,19,14,2), (1768,1,77,19,14,8), (1769,41,116,19,14,8), (1770,11,154,19,14,NULL), (1771,34,3,18,14,5), (1772,59,16,18,14,NULL),
    (1773,14,19,18,14,8), (1774,67,90,18,14,11), (1775,7,96,18,14,NULL), (1776,39,21,17,14,NULL), (1777,11,23,16,14,2), (1778,57,24,15,14,1), (1779,54,87,15,14,1), (1780,69,102,15,14,NULL),
    (1781,42,124,15,14,NULL), (1782,67,48,14,14,NULL), (1783,11,73,14,14,0), (1784,11,80,14,14,NULL), (1785,43,144,14,14,1), (1786,62,160,14,14,7), (1787,54,6,13,14,NULL), (1788,37,19,13,14,NULL),
    (1789,38,23,13,14,0), (1790,22,115,13,14,2), (1791,41,135,13,14,6), (1792,39,57,12,14,6), (1793,45,68,12,14,NULL), (1794,47,72,12,14,NULL), (1795,14,78,12,14,3), (1796,78,99,12,14,5),
    (1797,34,17,11,14,NULL), (1798,34,55,11,14,2), (1799,26,75,11,14,3), (1800,27,78,11,14,2);
INSERT INTO #SeedTx VALUES
    (1801,2,114,11,14,1), (1802,66,130,11,14,5), (1803,34,137,11,14,1), (1804,75,22,10,14,NULL), (1805,40,40,10,14,1), (1806,62,51,10,14,NULL), (1807,76,81,10,14,NULL), (1808,24,114,10,14,NULL),
    (1809,80,122,10,14,6), (1810,34,123,10,14,7), (1811,36,45,9,14,NULL), (1812,34,144,9,14,NULL), (1813,51,32,8,14,NULL), (1814,39,48,8,14,0), (1815,71,48,8,14,NULL), (1816,34,63,8,14,3),
    (1817,69,117,8,14,NULL), (1818,46,122,8,14,NULL), (1819,58,128,8,14,0), (1820,67,8,7,14,NULL), (1821,51,22,7,14,NULL), (1822,59,31,7,14,0), (1823,36,53,7,14,NULL), (1824,27,100,7,14,3),
    (1825,66,134,7,14,NULL), (1826,60,87,6,14,NULL), (1827,44,96,6,14,NULL), (1828,38,28,5,14,NULL), (1829,45,60,5,14,3), (1830,3,66,5,14,NULL), (1831,53,67,5,14,NULL), (1832,73,155,5,14,NULL),
    (1833,15,163,5,14,NULL), (1834,40,164,5,14,NULL), (1835,52,17,4,14,NULL), (1836,51,31,4,14,1), (1837,74,34,4,14,NULL), (1838,14,91,4,14,NULL), (1839,34,14,3,14,NULL), (1840,24,30,3,14,NULL),
    (1841,10,31,3,14,NULL), (1842,14,71,3,14,NULL), (1843,58,86,3,14,NULL), (1844,72,90,3,14,NULL), (1845,14,111,3,14,NULL), (1846,68,162,3,14,NULL), (1847,34,6,2,14,NULL), (1848,29,13,2,14,1),
    (1849,30,64,2,14,NULL), (1850,16,96,2,14,0), (1851,75,126,2,14,NULL), (1852,7,159,2,14,NULL), (1853,18,46,1,14,NULL), (1854,37,119,1,14,NULL);

DECLARE @Today DATE = CAST(GETDATE() AS DATE);
INSERT INTO dbo.BookTransactions (BookID, MemberID, IssueDate, DueDate, ReturnDate, TransactionStatus)
SELECT BookID, MemberID,
       DATEADD(DAY, -IssueDaysAgo, @Today),
       DATEADD(DAY, LoanDays - IssueDaysAgo, @Today),
       CASE WHEN ReturnDaysAgo IS NULL THEN NULL ELSE DATEADD(DAY, -ReturnDaysAgo, @Today) END,
       CASE WHEN ReturnDaysAgo IS NULL THEN 'Issued' ELSE 'Returned' END
FROM #SeedTx ORDER BY SeedNo;
DROP TABLE #SeedTx;
GO
-- <<SAMPLE DATA END>>

PRINT 'LibraryManagement database created successfully.';
GO
