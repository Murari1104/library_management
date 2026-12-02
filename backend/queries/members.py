"""
members.py — Member directory, profiles and add / edit / delete.
"""

import datetime
import re

from db import DatabaseError, call_proc_sets, execute, query, query_one

EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
STATUSES = ("Active", "Inactive", "Suspended")


def list_members(search=None, status=None, age_group=None):
    """Directory rows come from vw_MemberReadingSummary (age, totals, favourite category)."""
    clauses, params = [], []
    if search:
        clauses.append("(FullName LIKE ? OR Email LIKE ? OR CAST(MemberID AS VARCHAR(10)) = ?)")
        params += [f"%{search}%", f"%{search}%", search.strip()]
    if status:
        clauses.append("MemberStatus = ?")
        params.append(status)
    if age_group:
        clauses.append("AgeGroup = ?")
        params.append(age_group)
    where = (" WHERE " + " AND ".join(clauses)) if clauses else ""
    return query(f"""
        SELECT MemberID, FullName, Email, Phone, DateOfBirth, Age, AgeGroup, JoinedDate, MemberStatus,
               TotalBorrowed, CurrentlyIssued, OverdueCount, LastBorrowed, FavouriteCategory
        FROM dbo.vw_MemberReadingSummary
        {where}
        ORDER BY FullName;
    """, params)


def member_lookup():
    """Small list for the Issue form dropdown (active members only)."""
    return query("""
        SELECT MemberID, FullName, AgeGroup, CurrentlyIssued, OverdueCount
        FROM dbo.vw_MemberReadingSummary
        WHERE MemberStatus = 'Active'
        ORDER BY FullName;
    """)


def member_profile(member_id):
    # Stored procedure returns 3 result sets: summary, category preferences, history
    sets = call_proc_sets("EXEC dbo.usp_GetMemberProfile @MemberID = ?", (member_id,))
    if not sets or not sets[0]:
        raise DatabaseError("Member not found.", 404)
    return {
        "member": sets[0][0],
        "categories": sets[1] if len(sets) > 1 else [],
        "history": sets[2] if len(sets) > 2 else [],
    }


def _validate(data, partial=False):
    out = {}
    name = (data.get("FullName") or "").strip()
    email = (data.get("Email") or "").strip().lower()
    dob = (data.get("DateOfBirth") or "").strip()
    phone = (data.get("Phone") or "").strip() or None
    status = data.get("MemberStatus") or "Active"
    joined = (data.get("JoinedDate") or "").strip() or datetime.date.today().isoformat()

    if len(name) < 2:
        raise DatabaseError("Full name is required.")
    if not EMAIL_RE.match(email):
        raise DatabaseError("Please enter a valid email address.")
    try:
        dob_d = datetime.date.fromisoformat(dob)
        joined_d = datetime.date.fromisoformat(joined)
    except ValueError:
        raise DatabaseError("Dates must be in YYYY-MM-DD format.")
    if dob_d > datetime.date.today() or dob_d.year < 1900:
        raise DatabaseError("Date of birth looks wrong.")
    if joined_d < dob_d:
        raise DatabaseError("Joined date cannot be before date of birth.")
    if status not in STATUSES:
        raise DatabaseError("Status must be Active, Inactive or Suspended.")
    if phone and not re.match(r"^[0-9+\-() ]{6,20}$", phone):
        raise DatabaseError("Phone number can only contain digits, spaces and + - ( ).")
    out.update(FullName=name, Email=email, DateOfBirth=dob, Phone=phone, MemberStatus=status, JoinedDate=joined)
    return out


def create_member(data):
    d = _validate(data)
    row = query_one("""
        INSERT INTO dbo.Members (FullName, Email, DateOfBirth, Phone, JoinedDate, MemberStatus)
        OUTPUT INSERTED.MemberID
        VALUES (?, ?, ?, ?, ?, ?);
    """, (d["FullName"], d["Email"], d["DateOfBirth"], d["Phone"], d["JoinedDate"], d["MemberStatus"]))
    return row


def update_member(member_id, data):
    d = _validate(data)
    n = execute("""
        UPDATE dbo.Members
        SET FullName = ?, Email = ?, DateOfBirth = ?, Phone = ?, JoinedDate = ?, MemberStatus = ?
        WHERE MemberID = ?;
    """, (d["FullName"], d["Email"], d["DateOfBirth"], d["Phone"], d["JoinedDate"], d["MemberStatus"], member_id))
    if n == 0:
        raise DatabaseError("Member not found.", 404)
    return {"MemberID": member_id}


def delete_member(member_id):
    used = query_one("SELECT COUNT(*) AS n FROM dbo.BookTransactions WHERE MemberID = ?", (member_id,))
    if used and used["n"] > 0:
        raise DatabaseError(
            "This member has borrowing history, which the analytics depend on. "
            "Set their status to Inactive instead of deleting.", 409)
    n = execute("DELETE FROM dbo.Members WHERE MemberID = ?;", (member_id,))
    if n == 0:
        raise DatabaseError("Member not found.", 404)
    return {"deleted": member_id}
