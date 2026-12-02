"""
analytics.py — every number on the Overview and Reading Analytics pages.

All queries read dbo.vw_BorrowingDetails, which contains EVERY borrowing
(returned + still issued), so historical analytics never lose returned books.

Filters (all optional) come from the UI:
    date_from / date_to  -> IssueDate range
    category_id          -> one category
"""

from db import call_proc_sets, exec_proc, query, query_one

AGE_GROUPS = ["Under 13", "13-17", "18-25", "26-35", "36-50", "51+"]


# ---------------------------------------------------------------------------
# Filter helper — builds a parameterised WHERE clause (never string-concats
# user input into SQL, so it is safe from SQL injection).
# ---------------------------------------------------------------------------
def build_where(f, alias=""):
    p = f"{alias}." if alias else ""
    clauses, params = [], []
    if f.get("date_from"):
        clauses.append(f"{p}IssueDate >= ?")
        params.append(f["date_from"])
    if f.get("date_to"):
        clauses.append(f"{p}IssueDate <= ?")
        params.append(f["date_to"])
    if f.get("category_id"):
        clauses.append(f"{p}CategoryID = ?")
        params.append(int(f["category_id"]))
    if f.get("age_group"):
        clauses.append(f"{p}AgeGroup = ?")
        params.append(f["age_group"])
    where = (" WHERE " + " AND ".join(clauses)) if clauses else ""
    return where, params


# ---------------------------------------------------------------------------
# KPI cards
# ---------------------------------------------------------------------------
def dashboard_summary():
    # Stored procedure returns all KPIs in one row
    return query_one("EXEC dbo.usp_DashboardSummary")


# ---------------------------------------------------------------------------
# A. Reading preferences by age group
# ---------------------------------------------------------------------------
def age_group_overview(f):
    where, params = build_where(f)
    # Borrowings, distinct readers and borrowings-per-reader for each age group
    totals = query(f"""
        SELECT AgeGroup, AgeGroupOrder,
               Borrowings    = COUNT(*),
               UniqueReaders = COUNT(DISTINCT MemberID),
               PerReader     = CAST(1.0 * COUNT(*) / COUNT(DISTINCT MemberID) AS DECIMAL(6,1))
        FROM dbo.vw_BorrowingDetails
        {where}
        GROUP BY AgeGroup, AgeGroupOrder
        ORDER BY AgeGroupOrder;
    """, params)

    # Top category per age group comes from the stored procedure (uses RANK())
    sql, params_ = exec_proc("dbo.usp_ReadingPreferencesByAgeGroup",
                             FromDate=f.get("date_from"), ToDate=f.get("date_to"),
                             CategoryID=int(f["category_id"]) if f.get("category_id") else None)
    top = call_proc_sets(sql, params_)
    top_rows = top[0] if top else []

    # Second and third favourite per group, for richer cards (ROW_NUMBER)
    ranked = query(f"""
        WITH Counts AS (
            SELECT AgeGroup, CategoryName, Borrowings = COUNT(*)
            FROM dbo.vw_BorrowingDetails
            {where}
            GROUP BY AgeGroup, CategoryName
        )
        SELECT AgeGroup, CategoryName, Borrowings,
               rn = ROW_NUMBER() OVER (PARTITION BY AgeGroup ORDER BY Borrowings DESC, CategoryName)
        FROM Counts;
    """, params)

    by_group = {g: {"ageGroup": g, "borrowings": 0, "uniqueReaders": 0, "perReader": 0,
                    "topCategories": []} for g in AGE_GROUPS}
    for r in totals:
        g = by_group[r["AgeGroup"]]
        g.update(borrowings=r["Borrowings"], uniqueReaders=r["UniqueReaders"], perReader=r["PerReader"])
    for r in sorted(ranked, key=lambda x: x["rn"]):
        if r["rn"] <= 3:
            by_group[r["AgeGroup"]]["topCategories"].append(
                {"category": r["CategoryName"], "borrowings": r["Borrowings"]})
    for r in top_rows:
        by_group[r["AgeGroup"]]["topShare"] = r["SharePct"]
    return [by_group[g] for g in AGE_GROUPS]


# ---------------------------------------------------------------------------
# B. Most popular categories (count, % of all borrowings, unique readers)
# LEFT JOIN from Categories so categories with zero borrowings still appear.
# ---------------------------------------------------------------------------
def popular_categories(f):
    where, params = build_where(f)
    return query(f"""
        WITH F AS (
            SELECT CategoryID, MemberID
            FROM dbo.vw_BorrowingDetails
            {where}
        )
        SELECT c.CategoryID, c.CategoryName,
               Borrowings    = COUNT(F.CategoryID),
               SharePct      = CAST(100.0 * COUNT(F.CategoryID)
                                    / NULLIF(SUM(COUNT(F.CategoryID)) OVER (), 0) AS DECIMAL(5,1)),
               UniqueReaders = COUNT(DISTINCT F.MemberID)
        FROM dbo.Categories AS c
        LEFT JOIN F ON F.CategoryID = c.CategoryID
        GROUP BY c.CategoryID, c.CategoryName
        ORDER BY Borrowings DESC, c.CategoryName;
    """, params)


# ---------------------------------------------------------------------------
# C. Age group x category matrix (heatmap / grouped bars)
# ---------------------------------------------------------------------------
def heatmap(f):
    where, params = build_where(f)
    rows = query(f"""
        SELECT AgeGroup, CategoryName, Borrowings = COUNT(*)
        FROM dbo.vw_BorrowingDetails
        {where}
        GROUP BY AgeGroup, CategoryName;
    """, params)
    categories = [r["CategoryName"] for r in query("SELECT CategoryName FROM dbo.Categories ORDER BY CategoryID")]
    matrix = {g: {c: 0 for c in categories} for g in AGE_GROUPS}
    for r in rows:
        matrix[r["AgeGroup"]][r["CategoryName"]] = r["Borrowings"]
    return {
        "ageGroups": AGE_GROUPS,
        "categories": categories,
        "values": [[matrix[g][c] for c in categories] for g in AGE_GROUPS],
    }


def heatmap_long(f):
    """Flat version of the heatmap for CSV export."""
    h = heatmap(f)
    out = []
    for gi, g in enumerate(h["ageGroups"]):
        total = sum(h["values"][gi]) or 1
        for ci, c in enumerate(h["categories"]):
            v = h["values"][gi][ci]
            out.append({"AgeGroup": g, "Category": c, "Borrowings": v,
                        "ShareOfAgeGroupPct": round(100 * v / total, 1)})
    return out


# ---------------------------------------------------------------------------
# D. Most popular books (optionally inside one age group)
# ---------------------------------------------------------------------------
def top_books(f, limit=10):
    where, params = build_where(f)
    return query(f"""
        SELECT TOP (?) BookID, Title, Author, CategoryName,
               Borrowings    = COUNT(*),
               UniqueReaders = COUNT(DISTINCT MemberID)
        FROM dbo.vw_BorrowingDetails
        {where}
        GROUP BY BookID, Title, Author, CategoryName
        ORDER BY Borrowings DESC, UniqueReaders DESC, Title;
    """, [int(limit)] + params)


def top_books_per_age_group(f, per_group=3):
    """Most popular books WITHIN each age group (ROW_NUMBER per partition)."""
    where, params = build_where(f)
    rows = query(f"""
        WITH Counts AS (
            SELECT AgeGroup, AgeGroupOrder, BookID, Title, Author, CategoryName, Borrowings = COUNT(*)
            FROM dbo.vw_BorrowingDetails
            {where}
            GROUP BY AgeGroup, AgeGroupOrder, BookID, Title, Author, CategoryName
        ),
        Ranked AS (
            SELECT *, rn = ROW_NUMBER() OVER (PARTITION BY AgeGroup ORDER BY Borrowings DESC, Title)
            FROM Counts
        )
        SELECT AgeGroup, AgeGroupOrder, rn AS RankInGroup, Title, Author, CategoryName, Borrowings
        FROM Ranked
        WHERE rn <= ?
        ORDER BY AgeGroupOrder, rn;
    """, params + [int(per_group)])
    return rows


# ---------------------------------------------------------------------------
# E. Reader demographics
# ---------------------------------------------------------------------------
def demographics():
    members_by_group = query("""
        SELECT AgeGroup, AgeGroupOrder,
               Members  = COUNT(*),
               Active   = SUM(CASE WHEN MemberStatus = 'Active' THEN 1 ELSE 0 END)
        FROM dbo.vw_MemberProfile
        GROUP BY AgeGroup, AgeGroupOrder
        ORDER BY AgeGroupOrder;
    """)
    found = {r["AgeGroup"]: r for r in members_by_group}
    members_by_group = [found.get(g, {"AgeGroup": g, "Members": 0, "Active": 0}) for g in AGE_GROUPS]

    # New members per month for the last 24 months (months with 0 are filled in Python)
    new_members = query("""
        SELECT JoinMonth = DATEFROMPARTS(YEAR(JoinedDate), MONTH(JoinedDate), 1),
               NewMembers = COUNT(*)
        FROM dbo.Members
        WHERE JoinedDate >= DATEADD(MONTH, -23, DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1))
        GROUP BY DATEFROMPARTS(YEAR(JoinedDate), MONTH(JoinedDate), 1)
        ORDER BY JoinMonth;
    """)
    months = month_range(24)
    nm = {r["JoinMonth"]: r["NewMembers"] for r in new_members}
    new_members = [{"month": m, "newMembers": nm.get(m, 0)} for m in months]

    status = query("""
        SELECT MemberStatus, Members = COUNT(*)
        FROM dbo.Members
        GROUP BY MemberStatus
        ORDER BY Members DESC;
    """)

    # "Engaged" = borrowed something in the last 90 days
    engagement = query_one("""
        SELECT
            EngagedReaders = (SELECT COUNT(DISTINCT MemberID) FROM dbo.BookTransactions
                              WHERE IssueDate >= DATEADD(DAY, -90, CAST(GETDATE() AS DATE))),
            TotalMembers   = (SELECT COUNT(*) FROM dbo.Members);
    """)
    return {"byAgeGroup": members_by_group, "newMembers": new_members,
            "status": status, "engagement": engagement}


def month_range(n):
    """Last n month-start dates as 'YYYY-MM-01' strings, oldest first."""
    import datetime as dt
    today = dt.date.today()
    y, m = today.year, today.month
    out = []
    for _ in range(n):
        out.append(f"{y:04d}-{m:02d}-01")
        m -= 1
        if m == 0:
            y, m = y - 1, 12
    return list(reversed(out))


# ---------------------------------------------------------------------------
# F. Monthly reading trends by category
# ---------------------------------------------------------------------------
def monthly_trends(f):
    where, params = build_where(f)
    rows = query(f"""
        SELECT IssueMonth, CategoryName, Borrowings = COUNT(*)
        FROM dbo.vw_BorrowingDetails
        {where}
        GROUP BY IssueMonth, CategoryName
        ORDER BY IssueMonth;
    """, params)
    months = sorted({r["IssueMonth"] for r in rows})
    if months:  # fill gaps so the x-axis is continuous
        months = fill_months(months[0], months[-1])
    cats = {}
    for r in rows:
        cats.setdefault(r["CategoryName"], {})[r["IssueMonth"]] = r["Borrowings"]
    series = [{"category": c, "values": [v.get(m, 0) for m in months]} for c, v in cats.items()]
    series.sort(key=lambda s: -sum(s["values"]))
    totals = [sum(s["values"][i] for s in series) for i in range(len(months))]
    return {"months": months, "series": series, "totals": totals}


def fill_months(first, last):
    y, m = int(first[:4]), int(first[5:7])
    ly, lm = int(last[:4]), int(last[5:7])
    out = []
    while (y, m) <= (ly, lm):
        out.append(f"{y:04d}-{m:02d}-01")
        m += 1
        if m == 13:
            y, m = y + 1, 1
    return out


def monthly_trends_long(f):
    t = monthly_trends(f)
    return [{"Month": m[:7], "Category": s["category"], "Borrowings": s["values"][i]}
            for s in t["series"] for i, m in enumerate(t["months"])]


# ---------------------------------------------------------------------------
# Frequent borrowers (no contact details — names only)
# ---------------------------------------------------------------------------
def frequent_borrowers(f, limit=10):
    where, params = build_where(f)
    return query(f"""
        SELECT TOP (?) MemberID, MemberName,
               Borrowings  = COUNT(*),
               Categories  = COUNT(DISTINCT CategoryID),
               LastBorrowed = MAX(IssueDate)
        FROM dbo.vw_BorrowingDetails
        {where}
        GROUP BY MemberID, MemberName
        ORDER BY Borrowings DESC, MemberName;
    """, [int(limit)] + params)


# ---------------------------------------------------------------------------
# Key-question insights (answers the questions in the project brief)
# ---------------------------------------------------------------------------
def insights(f):
    groups = age_group_overview(f)
    h = heatmap(f)
    cats = popular_categories(f)
    cat_idx = {c: i for i, c in enumerate(h["categories"])}

    def col(group, category):
        gi = h["ageGroups"].index(group)
        return h["values"][gi][cat_idx[category]] if category in cat_idx else 0

    top_group = max(groups, key=lambda g: g["borrowings"]) if groups else None
    g1825 = next((g for g in groups if g["ageGroup"] == "18-25"), None)

    young = ["Under 13", "13-17"]
    young_edu = sum(col(g, "Education") for g in young)
    young_tech = sum(col(g, "Technology") for g in young)

    adult = ["26-35", "36-50", "51+"]
    adult_totals = {c: sum(col(g, c) for g in adult) for c in h["categories"]}
    adult_top = sorted(adult_totals.items(), key=lambda kv: -kv[1])[:3]

    where, params = build_where(f)
    heavy = query_one(f"""
        SELECT HeavyReaders = COUNT(*) FROM (
            SELECT MemberID FROM dbo.vw_BorrowingDetails {where}
            GROUP BY MemberID HAVING COUNT(*) > 5
        ) AS x;
    """, params)

    return {
        "topAgeGroup": top_group and {"ageGroup": top_group["ageGroup"], "borrowings": top_group["borrowings"]},
        "favourite18to25": g1825 and g1825["topCategories"][:1] and g1825["topCategories"][0],
        "youngEducationVsTechnology": {"education": young_edu, "technology": young_tech},
        "adultTopCategories": [{"category": c, "borrowings": v} for c, v in adult_top],
        "topCategory": cats[0] if cats and cats[0]["Borrowings"] else None,
        "heavyReaders": heavy["HeavyReaders"] if heavy else 0,
    }
