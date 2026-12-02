"""
categories.py — Category list with live statistics and add / edit / delete.
"""

from db import DatabaseError, execute, query, query_one


def list_categories():
    # LEFT JOINs keep categories that have no books / no borrowings yet
    return query("""
        SELECT c.CategoryID, c.CategoryName, c.Description,
               Titles        = ISNULL(b.Titles, 0),
               Copies        = ISNULL(b.Copies, 0),
               Borrowings    = ISNULL(t.Borrowings, 0),
               UniqueReaders = ISNULL(t.UniqueReaders, 0),
               OnLoan        = ISNULL(t.OnLoan, 0),
               Last90Days    = ISNULL(t.Last90Days, 0)
        FROM dbo.Categories AS c
        LEFT JOIN (
            SELECT CategoryID, Titles = COUNT(*), Copies = SUM(TotalCopies)
            FROM dbo.Books GROUP BY CategoryID
        ) AS b ON b.CategoryID = c.CategoryID
        LEFT JOIN (
            SELECT bk.CategoryID,
                   Borrowings    = COUNT(*),
                   UniqueReaders = COUNT(DISTINCT tx.MemberID),
                   OnLoan        = SUM(CASE WHEN tx.TransactionStatus = 'Issued' THEN 1 ELSE 0 END),
                   Last90Days    = SUM(CASE WHEN tx.IssueDate >= DATEADD(DAY, -90, CAST(GETDATE() AS DATE)) THEN 1 ELSE 0 END)
            FROM dbo.BookTransactions AS tx
            INNER JOIN dbo.Books AS bk ON bk.BookID = tx.BookID
            GROUP BY bk.CategoryID
        ) AS t ON t.CategoryID = c.CategoryID
        ORDER BY c.CategoryName;
    """)


def _validate(data):
    name = (data.get("CategoryName") or "").strip()
    desc = (data.get("Description") or "").strip() or None
    if len(name) < 2 or len(name) > 60:
        raise DatabaseError("Category name must be 2–60 characters.")
    if desc and len(desc) > 300:
        raise DatabaseError("Description must be 300 characters or fewer.")
    return name, desc


def create_category(data):
    name, desc = _validate(data)
    return query_one("""
        INSERT INTO dbo.Categories (CategoryName, Description)
        OUTPUT INSERTED.CategoryID
        VALUES (?, ?);
    """, (name, desc))


def update_category(category_id, data):
    name, desc = _validate(data)
    n = execute("UPDATE dbo.Categories SET CategoryName = ?, Description = ? WHERE CategoryID = ?;",
                (name, desc, category_id))
    if n == 0:
        raise DatabaseError("Category not found.", 404)
    return {"CategoryID": category_id}


def delete_category(category_id):
    used = query_one("SELECT COUNT(*) AS n FROM dbo.Books WHERE CategoryID = ?", (category_id,))
    if used and used["n"] > 0:
        raise DatabaseError(f"{used['n']} books belong to this category. Move or delete them first.", 409)
    n = execute("DELETE FROM dbo.Categories WHERE CategoryID = ?;", (category_id,))
    if n == 0:
        raise DatabaseError("Category not found.", 404)
    return {"deleted": category_id}
