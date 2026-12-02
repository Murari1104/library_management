"""
app.py — LIBRORA local web server (Flask).

What it does
------------
1. Serves the dashboard (the files in ../frontend) at http://localhost:5000
2. Exposes a small JSON API under /api/... that the dashboard calls.
   Every API call runs a real query against SQL Server (see queries/*.py).

Run it:
    python app.py            (from the backend folder, with the venv active)

Flask is only the "bridge" between the browser and SQL Server: browsers
cannot talk to SQL Server directly, so this file receives the browser's
request, runs the SQL through pyodbc, and returns the rows as JSON.
"""

import csv
import io
import os
import webbrowser
from pathlib import Path
from threading import Timer

from flask import Flask, Response, jsonify, request, send_from_directory
from werkzeug.exceptions import HTTPException

import db
from db import DatabaseError
from queries import analytics, books, categories, members, sql_explorer, transactions

FRONTEND = Path(__file__).resolve().parent.parent / "frontend"

app = Flask(__name__, static_folder=None)
app.json.sort_keys = False


# ---------------------------------------------------------------------------
# Error handling: every DatabaseError becomes {"error": "..."} with a status code
# ---------------------------------------------------------------------------
@app.errorhandler(DatabaseError)
def handle_db_error(exc):
    return jsonify(error=exc.message), exc.status


@app.errorhandler(404)
def not_found(_):
    if request.path.startswith("/api/"):
        return jsonify(error="Not found"), 404
    return send_from_directory(FRONTEND, "index.html")


@app.errorhandler(Exception)
def handle_unexpected(exc):
    if isinstance(exc, HTTPException):
        return jsonify(error=exc.description), exc.code
    app.logger.exception(exc)
    return jsonify(error=f"Unexpected server error: {exc}"), 500


def filters():
    """Read the common analytics filters from the query string."""
    a = request.args
    return {
        "date_from": a.get("from") or None,
        "date_to": a.get("to") or None,
        "category_id": a.get("category") or None,
        "age_group": a.get("ageGroup") or None,
    }


def body():
    return request.get_json(silent=True) or {}


# ---------------------------------------------------------------------------
# Frontend
# ---------------------------------------------------------------------------
@app.get("/")
def index():
    return send_from_directory(FRONTEND, "index.html")


@app.get("/<path:path>")
def static_files(path):
    if path.startswith("api/"):
        return jsonify(error="Not found"), 404
    if (FRONTEND / path).is_file():
        return send_from_directory(FRONTEND, path)
    return send_from_directory(FRONTEND, "index.html")


# ---------------------------------------------------------------------------
# Health / connection check
# ---------------------------------------------------------------------------
@app.get("/api/health")
def api_health():
    return jsonify(status="ok", database=db.health())


# ---------------------------------------------------------------------------
# Overview + Reading analytics
# ---------------------------------------------------------------------------
@app.get("/api/dashboard/summary")
def api_summary():
    return jsonify(analytics.dashboard_summary())


@app.get("/api/analytics/insights")
def api_insights():
    return jsonify(analytics.insights(filters()))


@app.get("/api/analytics/age-groups")
def api_age_groups():
    return jsonify(analytics.age_group_overview(filters()))


@app.get("/api/analytics/categories")
def api_popular_categories():
    return jsonify(analytics.popular_categories(filters()))


@app.get("/api/analytics/heatmap")
def api_heatmap():
    return jsonify(analytics.heatmap(filters()))


@app.get("/api/analytics/top-books")
def api_top_books():
    return jsonify(analytics.top_books(filters(), request.args.get("limit", 10)))


@app.get("/api/analytics/top-books-by-age")
def api_top_books_by_age():
    return jsonify(analytics.top_books_per_age_group(filters(), request.args.get("perGroup", 3)))


@app.get("/api/analytics/demographics")
def api_demographics():
    return jsonify(analytics.demographics())


@app.get("/api/analytics/monthly-trends")
def api_monthly():
    return jsonify(analytics.monthly_trends(filters()))


@app.get("/api/analytics/frequent-borrowers")
def api_frequent():
    return jsonify(analytics.frequent_borrowers(filters(), request.args.get("limit", 10)))


# ---------------------------------------------------------------------------
# CSV export — /api/export/<dataset>.csv?from=&to=&category=
# Aggregate exports never include email, phone or date of birth.
# ---------------------------------------------------------------------------
EXPORTS = {
    "categories": lambda f: analytics.popular_categories(f),
    "age-groups": lambda f: [
        {"AgeGroup": g["ageGroup"], "Borrowings": g["borrowings"], "UniqueReaders": g["uniqueReaders"],
         "BorrowingsPerReader": g["perReader"],
         "TopCategory": g["topCategories"][0]["category"] if g["topCategories"] else "",
         "TopCategoryBorrowings": g["topCategories"][0]["borrowings"] if g["topCategories"] else 0}
        for g in analytics.age_group_overview(f)],
    "heatmap": analytics.heatmap_long,
    "top-books": lambda f: analytics.top_books(f, 100),
    "top-books-by-age": lambda f: analytics.top_books_per_age_group(f, 10),
    "monthly-trends": analytics.monthly_trends_long,
    "frequent-borrowers": lambda f: analytics.frequent_borrowers(f, 100),
    "transactions": lambda f: transactions.list_transactions(
        status=request.args.get("status"), search=request.args.get("search"),
        date_from=f["date_from"], date_to=f["date_to"], category_id=f["category_id"],
        page=1, page_size=5000)["rows"],
}


@app.get("/api/export/<name>.csv")
def api_export(name):
    if name not in EXPORTS:
        raise DatabaseError("Unknown export.", 404)
    rows = EXPORTS[name](filters())
    out = io.StringIO()
    if rows:
        writer = csv.DictWriter(out, fieldnames=list(rows[0].keys()))
        writer.writeheader()
        writer.writerows(rows)
    return Response("﻿" + out.getvalue(),  # BOM so Excel opens UTF-8 correctly
                    mimetype="text/csv",
                    headers={"Content-Disposition": f"attachment; filename=librora-{name}.csv"})


# ---------------------------------------------------------------------------
# Members
# ---------------------------------------------------------------------------
@app.get("/api/members")
def api_members():
    a = request.args
    return jsonify(members.list_members(a.get("search"), a.get("status"), a.get("ageGroup")))


@app.get("/api/members/lookup")
def api_member_lookup():
    return jsonify(members.member_lookup())


@app.get("/api/members/<int:member_id>")
def api_member_profile(member_id):
    return jsonify(members.member_profile(member_id))


@app.post("/api/members")
def api_member_create():
    return jsonify(members.create_member(body())), 201


@app.put("/api/members/<int:member_id>")
def api_member_update(member_id):
    return jsonify(members.update_member(member_id, body()))


@app.delete("/api/members/<int:member_id>")
def api_member_delete(member_id):
    return jsonify(members.delete_member(member_id))


# ---------------------------------------------------------------------------
# Books
# ---------------------------------------------------------------------------
@app.get("/api/books")
def api_books():
    a = request.args
    return jsonify(books.list_books(a.get("search"), a.get("category"), a.get("availability")))


@app.get("/api/books/lookup")
def api_book_lookup():
    return jsonify(books.book_lookup())


@app.post("/api/books")
def api_book_create():
    return jsonify(books.create_book(body())), 201


@app.put("/api/books/<int:book_id>")
def api_book_update(book_id):
    return jsonify(books.update_book(book_id, body()))


@app.delete("/api/books/<int:book_id>")
def api_book_delete(book_id):
    return jsonify(books.delete_book(book_id))


# ---------------------------------------------------------------------------
# Categories
# ---------------------------------------------------------------------------
@app.get("/api/categories")
def api_categories():
    return jsonify(categories.list_categories())


@app.post("/api/categories")
def api_category_create():
    return jsonify(categories.create_category(body())), 201


@app.put("/api/categories/<int:category_id>")
def api_category_update(category_id):
    return jsonify(categories.update_category(category_id, body()))


@app.delete("/api/categories/<int:category_id>")
def api_category_delete(category_id):
    return jsonify(categories.delete_category(category_id))


# ---------------------------------------------------------------------------
# Transactions (issue / return / history)
# ---------------------------------------------------------------------------
@app.get("/api/transactions")
def api_transactions():
    a = request.args
    return jsonify(transactions.list_transactions(
        status=a.get("status"), search=a.get("search"), date_from=a.get("from"), date_to=a.get("to"),
        category_id=a.get("category"), member_id=a.get("member"),
        page=a.get("page", 1), page_size=a.get("pageSize", 25)))


@app.post("/api/transactions/issue")
def api_issue():
    return jsonify(transactions.issue_book(body())), 201


@app.post("/api/transactions/<int:transaction_id>/return")
def api_return(transaction_id):
    return jsonify(transactions.return_book(transaction_id, body().get("ReturnDate")))


# ---------------------------------------------------------------------------
# SQL Explorer
# ---------------------------------------------------------------------------
@app.get("/api/sql/queries")
def api_sql_catalogue():
    return jsonify(sql_explorer.catalogue())


@app.get("/api/sql/queries/<query_id>/run")
def api_sql_run(query_id):
    return jsonify(sql_explorer.run_catalogue_query(query_id))


@app.post("/api/sql/console")
def api_sql_console():
    return jsonify(sql_explorer.run_console(body().get("sql", "")))


# ---------------------------------------------------------------------------
if __name__ == "__main__":
    port = int(os.getenv("APP_PORT", "5000"))
    url = f"http://localhost:{port}"
    print(f"\n  LIBRORA is running ->  {url}\n  Press CTRL+C to stop.\n")
    if os.getenv("OPEN_BROWSER", "yes").lower() in ("yes", "true", "1"):
        Timer(1.2, lambda: webbrowser.open(url)).start()
    app.run(host="127.0.0.1", port=port, debug=False)
