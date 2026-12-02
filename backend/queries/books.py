"""
books.py — Book inventory (live availability) and add / edit / delete.
"""

import datetime
import re

from db import DatabaseError, execute, query, query_one


def list_books(search=None, category_id=None, availability=None):
    clauses, params = [], []
    if search:
        clauses.append("(Title LIKE ? OR Author LIKE ? OR ISBN LIKE ?)")
        params += [f"%{search}%"] * 3
    if category_id:
        clauses.append("CategoryID = ?")
        params.append(int(category_id))
    if availability == "available":
        clauses.append("CopiesAvailable > 0")
    elif availability == "out":
        clauses.append("CopiesAvailable <= 0")
    elif availability == "never":
        clauses.append("TimesBorrowed = 0")
    where = (" WHERE " + " AND ".join(clauses)) if clauses else ""
    return query(f"""
        SELECT BookID, Title, Author, ISBN, CategoryID, CategoryName, Publisher, PublishedYear,
               TotalCopies, CopiesIssued, CopiesAvailable, TimesBorrowed, UniqueReaders, LastBorrowed
        FROM dbo.vw_BookInventory
        {where}
        ORDER BY Title;
    """, params)


def book_lookup():
    """Books with at least one copy on the shelf — for the Issue form."""
    return query("""
        SELECT BookID, Title, Author, CategoryName, CopiesAvailable, TotalCopies
        FROM dbo.vw_BookInventory
        WHERE CopiesAvailable > 0
        ORDER BY Title;
    """)


def _validate(data):
    title = (data.get("Title") or "").strip()
    author = (data.get("Author") or "").strip()
    isbn = (data.get("ISBN") or "").strip()
    publisher = (data.get("Publisher") or "").strip() or None
    try:
        category_id = int(data.get("CategoryID"))
        copies = int(data.get("TotalCopies", 1))
        year = data.get("PublishedYear")
        year = int(year) if str(year or "").strip() else None
    except (TypeError, ValueError):
        raise DatabaseError("Category, copies and year must be numbers.")
    if not title or not author:
        raise DatabaseError("Title and author are required.")
    if not re.match(r"^[0-9Xx\-]{10,17}$", isbn):
        raise DatabaseError("ISBN must be 10–17 characters: digits, hyphens or X.")
    if copies < 0 or copies > 500:
        raise DatabaseError("Total copies must be between 0 and 500.")
    if year is not None and not (1450 <= year <= datetime.date.today().year + 1):
        raise DatabaseError("Published year looks wrong.")
    if not query_one("SELECT 1 AS ok FROM dbo.Categories WHERE CategoryID = ?", (category_id,)):
        raise DatabaseError("Category not found.")
    return dict(Title=title, Author=author, ISBN=isbn, CategoryID=category_id,
                Publisher=publisher, PublishedYear=year, TotalCopies=copies)


def create_book(data):
    d = _validate(data)
    return query_one("""
        INSERT INTO dbo.Books (Title, Author, ISBN, CategoryID, Publisher, PublishedYear, TotalCopies)
        OUTPUT INSERTED.BookID
        VALUES (?, ?, ?, ?, ?, ?, ?);
    """, (d["Title"], d["Author"], d["ISBN"], d["CategoryID"], d["Publisher"], d["PublishedYear"], d["TotalCopies"]))


def update_book(book_id, data):
    d = _validate(data)
    issued = query_one("SELECT CopiesIssued FROM dbo.vw_BookInventory WHERE BookID = ?", (book_id,))
    if not issued:
        raise DatabaseError("Book not found.", 404)
    if d["TotalCopies"] < issued["CopiesIssued"]:
        raise DatabaseError(f"{issued['CopiesIssued']} copies are currently issued, "
                            "so total copies cannot be lower than that.")
    execute("""
        UPDATE dbo.Books
        SET Title = ?, Author = ?, ISBN = ?, CategoryID = ?, Publisher = ?, PublishedYear = ?, TotalCopies = ?
        WHERE BookID = ?;
    """, (d["Title"], d["Author"], d["ISBN"], d["CategoryID"], d["Publisher"], d["PublishedYear"],
          d["TotalCopies"], book_id))
    return {"BookID": book_id}


def delete_book(book_id):
    used = query_one("SELECT COUNT(*) AS n FROM dbo.BookTransactions WHERE BookID = ?", (book_id,))
    if used and used["n"] > 0:
        raise DatabaseError(
            "This book has borrowing history, which the analytics depend on, so it cannot be deleted. "
            "Set its total copies to 0 to withdraw it instead.", 409)
    n = execute("DELETE FROM dbo.Books WHERE BookID = ?;", (book_id,))
    if n == 0:
        raise DatabaseError("Book not found.", 404)
    return {"deleted": book_id}
