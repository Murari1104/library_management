"""
transactions.py — Issue, return and transaction history.

Issuing and returning go through stored procedures (usp_IssueBook,
usp_ReturnBook) so the library rules live inside SQL Server.
"""

from db import DatabaseError, exec_proc, query, query_one


def list_transactions(status=None, search=None, date_from=None, date_to=None,
                      category_id=None, member_id=None, page=1, page_size=25):
    clauses, params = [], []
    if status in ("Issued", "Overdue", "Returned"):
        clauses.append("EffectiveStatus = ?")
        params.append(status)
    elif status == "Open":          # everything not yet returned
        clauses.append("TransactionStatus = 'Issued'")
    if search:
        clauses.append("(Title LIKE ? OR MemberName LIKE ? OR CAST(TransactionID AS VARCHAR(10)) = ?)")
        params += [f"%{search}%", f"%{search}%", search.strip()]
    if date_from:
        clauses.append("IssueDate >= ?")
        params.append(date_from)
    if date_to:
        clauses.append("IssueDate <= ?")
        params.append(date_to)
    if category_id:
        clauses.append("CategoryID = ?")
        params.append(int(category_id))
    if member_id:
        clauses.append("MemberID = ?")
        params.append(int(member_id))
    where = (" WHERE " + " AND ".join(clauses)) if clauses else ""

    page = max(1, int(page))
    page_size = min(max(1, int(page_size)), 5000)
    total = query_one(f"SELECT COUNT(*) AS n FROM dbo.vw_BorrowingDetails {where}", params)["n"]
    # OFFSET ... FETCH = server-side paging
    rows = query(f"""
        SELECT TransactionID, IssueDate, DueDate, ReturnDate, EffectiveStatus, DaysOverdue,
               BookID, Title, Author, CategoryName, MemberID, MemberName, AgeGroup
        FROM dbo.vw_BorrowingDetails
        {where}
        ORDER BY
            CASE EffectiveStatus WHEN 'Overdue' THEN 0 WHEN 'Issued' THEN 1 ELSE 2 END
                * CASE WHEN ? = 1 THEN 1 ELSE 0 END,
            IssueDate DESC, TransactionID DESC
        OFFSET ? ROWS FETCH NEXT ? ROWS ONLY;
    """, params + [1 if status == "Open" else 0, (page - 1) * page_size, page_size])
    return {"total": total, "page": page, "pageSize": page_size, "rows": rows}


def issue_book(data):
    try:
        book_id = int(data.get("BookID"))
        member_id = int(data.get("MemberID"))
        loan_days = int(data.get("LoanDays") or 14)
    except (TypeError, ValueError):
        raise DatabaseError("Choose a member and a book.")
    row = query_one("EXEC dbo.usp_IssueBook @BookID = ?, @MemberID = ?, @LoanDays = ?",
                    (book_id, member_id, loan_days))
    return row


def return_book(transaction_id, return_date=None):
    sql, params = exec_proc("dbo.usp_ReturnBook", TransactionID=int(transaction_id), ReturnDate=return_date)
    row = query_one(sql, params)
    if not row:
        raise DatabaseError("Return failed.", 500)
    return row
