"""
LIBRORA — synthetic sample-data generator  (OPTIONAL TOOL)
===========================================================

You do NOT need to run this. database/schema.sql already contains the
generated data. Run it only if you want to change the amount or shape
of the demo data:

    python database/tools/generate_sample_data.py

It rewrites the block between
    -- <<SAMPLE DATA START>>   and   -- <<SAMPLE DATA END>>
inside database/schema.sql.

Design of the fake data
-----------------------
* Fixed random seed -> identical data on every machine.
* Every date is stored as "N days before today" and converted with
  DATEADD(DAY, -N, @Today) inside SQL Server, so the demo always covers
  the most recent 24 months, whenever it is installed.
* Each age group has different reading tastes (weights below) so the
  analytics have real patterns to discover — e.g. 18-25 lean towards
  Technology, 51+ towards History / Literature / Philosophy.
* A few members never borrow and a few books are never borrowed, so
  the "never borrowed" queries (H, I) return rows.
"""

import random
import re
from datetime import date, timedelta
from pathlib import Path

SEED = 20261203
REF_TODAY = date(2026, 12, 3)        # only used to shape the data; SQL uses GETDATE()
HISTORY_DAYS = 730                   # 24 months of borrowing history
rng = random.Random(SEED)

# ----------------------------------------------------------------------------
# Categories (order = CategoryID 1..10)
# ----------------------------------------------------------------------------
CATEGORIES = [
    ("Education", "Textbooks, exam preparation, encyclopaedias and study guides."),
    ("Technology", "Programming, computing, engineering and the digital world."),
    ("Science", "Physics, biology, astronomy and popular science."),
    ("Philosophy", "Classical and modern philosophy, ethics and thought."),
    ("Fiction", "Novels and stories across all genres."),
    ("History", "World, Indian and military history, biographies of eras."),
    ("Business", "Management, entrepreneurship, finance and strategy."),
    ("Psychology", "Human behaviour, cognition and mental well-being."),
    ("Self Development", "Habits, productivity, communication and growth."),
    ("Literature", "Classic literature, poetry and literary criticism."),
]
CAT_INDEX = {name: i + 1 for i, (name, _) in enumerate(CATEGORIES)}

# ----------------------------------------------------------------------------
# Books: (title, author, publisher, year, copies)  — real titles, fake ISBNs
# ----------------------------------------------------------------------------
BOOKS = {
    "Education": [
        ("NCERT Mathematics Class 10", "NCERT", "NCERT", 2023, 6),
        ("Oxford Student Atlas for India", "Oxford University Press", "Oxford University Press", 2022, 4),
        ("Children's Illustrated Encyclopedia", "DK", "Dorling Kindersley", 2021, 4),
        ("Word Power Made Easy", "Norman Lewis", "Penguin", 2015, 5),
        ("Quantitative Aptitude for Competitive Examinations", "R.S. Aggarwal", "S. Chand", 2022, 6),
        ("High School English Grammar and Composition", "Wren & Martin", "S. Chand", 2020, 5),
        ("Concepts of Physics Vol. 1", "H.C. Verma", "Bharati Bhawan", 2019, 5),
        ("How to Read a Book", "Mortimer J. Adler", "Simon & Schuster", 1972, 2),
    ],
    "Technology": [
        ("Clean Code", "Robert C. Martin", "Prentice Hall", 2008, 5),
        ("Head First Java", "Kathy Sierra & Bert Bates", "O'Reilly Media", 2022, 5),
        ("Introduction to Algorithms", "Cormen, Leiserson, Rivest & Stein", "MIT Press", 2022, 4),
        ("Designing Data-Intensive Applications", "Martin Kleppmann", "O'Reilly Media", 2017, 3),
        ("The Pragmatic Programmer", "David Thomas & Andrew Hunt", "Addison-Wesley", 2019, 4),
        ("Python Crash Course", "Eric Matthes", "No Starch Press", 2023, 5),
        ("Computer Networking: A Top-Down Approach", "Kurose & Ross", "Pearson", 2021, 3),
        ("Hello World: How to be Human in the Age of the Machine", "Hannah Fry", "W. W. Norton", 2018, 2),
        ("Spring in Action", "Craig Walls", "Manning", 2022, 3),
    ],
    "Science": [
        ("A Brief History of Time", "Stephen Hawking", "Bantam", 1988, 4),
        ("Cosmos", "Carl Sagan", "Random House", 1980, 3),
        ("The Selfish Gene", "Richard Dawkins", "Oxford University Press", 1976, 3),
        ("Brief Answers to the Big Questions", "Stephen Hawking", "Bantam", 2018, 3),
        ("The Gene: An Intimate History", "Siddhartha Mukherjee", "Scribner", 2016, 3),
        ("Astrophysics for People in a Hurry", "Neil deGrasse Tyson", "W. W. Norton", 2017, 4),
        ("Wings of Fire", "A.P.J. Abdul Kalam", "Universities Press", 1999, 5),
        ("The Elegant Universe", "Brian Greene", "W. W. Norton", 1999, 2),
    ],
    "Philosophy": [
        ("Meditations", "Marcus Aurelius", "Penguin Classics", 2006, 4),
        ("The Republic", "Plato", "Penguin Classics", 2007, 3),
        ("Beyond Good and Evil", "Friedrich Nietzsche", "Penguin Classics", 2003, 2),
        ("Sophie's World", "Jostein Gaarder", "Phoenix", 1995, 3),
        ("The Bhagavad Gita", "Eknath Easwaran (trans.)", "Nilgiri Press", 2007, 4),
        ("Man's Search for Meaning", "Viktor E. Frankl", "Beacon Press", 2006, 4),
        ("The Myth of Sisyphus", "Albert Camus", "Vintage", 1991, 2),
        ("Critique of Pure Reason", "Immanuel Kant", "Cambridge University Press", 1999, 1),
    ],
    "Fiction": [
        ("Harry Potter and the Philosopher's Stone", "J.K. Rowling", "Bloomsbury", 1997, 6),
        ("Charlotte's Web", "E.B. White", "HarperCollins", 1952, 4),
        ("Matilda", "Roald Dahl", "Puffin", 1988, 4),
        ("The Alchemist", "Paulo Coelho", "HarperOne", 1993, 5),
        ("The Hunger Games", "Suzanne Collins", "Scholastic", 2008, 4),
        ("Project Hail Mary", "Andy Weir", "Ballantine", 2021, 3),
        ("The White Tiger", "Aravind Adiga", "HarperCollins India", 2008, 3),
        ("Malgudi Days", "R.K. Narayan", "Indian Thought Publications", 1943, 4),
        ("Wonder", "R.J. Palacio", "Knopf", 2012, 4),
    ],
    "History": [
        ("Sapiens: A Brief History of Humankind", "Yuval Noah Harari", "Harper", 2015, 5),
        ("India After Gandhi", "Ramachandra Guha", "Picador", 2007, 3),
        ("The Discovery of India", "Jawaharlal Nehru", "Penguin India", 1946, 3),
        ("Guns, Germs, and Steel", "Jared Diamond", "W. W. Norton", 1997, 3),
        ("The Anarchy", "William Dalrymple", "Bloomsbury", 2019, 3),
        ("Freedom at Midnight", "Larry Collins & Dominique Lapierre", "Vikas", 1975, 3),
        ("The Silk Roads", "Peter Frankopan", "Bloomsbury", 2015, 2),
        ("A People's History of the United States", "Howard Zinn", "Harper Perennial", 1980, 1),
    ],
    "Business": [
        ("Zero to One", "Peter Thiel", "Crown Business", 2014, 4),
        ("The Lean Startup", "Eric Ries", "Crown Business", 2011, 4),
        ("Rich Dad Poor Dad", "Robert T. Kiyosaki", "Plata Publishing", 1997, 5),
        ("The Psychology of Money", "Morgan Housel", "Harriman House", 2020, 5),
        ("Good to Great", "Jim Collins", "HarperBusiness", 2001, 3),
        ("The Intelligent Investor", "Benjamin Graham", "Harper", 2006, 3),
        ("Shoe Dog", "Phil Knight", "Scribner", 2016, 3),
        ("The Hard Thing About Hard Things", "Ben Horowitz", "HarperBusiness", 2014, 2),
    ],
    "Psychology": [
        ("Thinking, Fast and Slow", "Daniel Kahneman", "Farrar, Straus and Giroux", 2011, 4),
        ("Influence: The Psychology of Persuasion", "Robert B. Cialdini", "Harper Business", 2006, 3),
        ("Emotional Intelligence", "Daniel Goleman", "Bantam", 1995, 3),
        ("Quiet", "Susan Cain", "Crown", 2012, 3),
        ("The Body Keeps the Score", "Bessel van der Kolk", "Viking", 2014, 2),
        ("Predictably Irrational", "Dan Ariely", "HarperCollins", 2008, 3),
        ("Mindset", "Carol S. Dweck", "Random House", 2006, 4),
    ],
    "Self Development": [
        ("Atomic Habits", "James Clear", "Avery", 2018, 6),
        ("Deep Work", "Cal Newport", "Grand Central", 2016, 4),
        ("The 7 Habits of Highly Effective People", "Stephen R. Covey", "Free Press", 1989, 4),
        ("Ikigai", "Hector Garcia & Francesc Miralles", "Penguin", 2017, 5),
        ("How to Win Friends and Influence People", "Dale Carnegie", "Simon & Schuster", 1936, 4),
        ("The Power of Your Subconscious Mind", "Joseph Murphy", "Prentice Hall", 1963, 3),
        ("Can't Hurt Me", "David Goggins", "Lioncrest", 2018, 3),
    ],
    "Literature": [
        ("Pride and Prejudice", "Jane Austen", "Penguin Classics", 1813, 3),
        ("Gitanjali", "Rabindranath Tagore", "Macmillan", 1912, 3),
        ("One Hundred Years of Solitude", "Gabriel Garcia Marquez", "Harper Perennial", 1967, 3),
        ("To Kill a Mockingbird", "Harper Lee", "J.B. Lippincott", 1960, 4),
        ("The God of Small Things", "Arundhati Roy", "IndiaInk", 1997, 3),
        ("1984", "George Orwell", "Secker & Warburg", 1949, 4),
        ("Crime and Punishment", "Fyodor Dostoevsky", "Penguin Classics", 1866, 2),
        ("Midnight's Children", "Salman Rushdie", "Jonathan Cape", 1981, 2),
    ],
}

# Books deliberately never borrowed (demo for query I)
NEVER_BORROWED = {
    "Critique of Pure Reason",
    "A People's History of the United States",
    "The Elegant Universe",
    "How to Read a Book",
}

# Popularity multipliers so some titles are clear favourites
STAR_BOOKS = {
    "Atomic Habits": 3.2, "Clean Code": 2.6, "Harry Potter and the Philosopher's Stone": 3.0,
    "Sapiens: A Brief History of Humankind": 2.6, "The Psychology of Money": 2.4,
    "Head First Java": 2.4, "The Alchemist": 2.2, "Wings of Fire": 2.4,
    "Ikigai": 2.0, "Introduction to Algorithms": 1.9, "Python Crash Course": 2.1,
    "Thinking, Fast and Slow": 1.9, "Meditations": 1.8, "Matilda": 1.9,
    "NCERT Mathematics Class 10": 2.2, "Rich Dad Poor Dad": 1.8, "1984": 1.8,
    "Children's Illustrated Encyclopedia": 2.0, "Concepts of Physics Vol. 1": 2.0,
}

# ----------------------------------------------------------------------------
# Age groups: (label, min_age, max_age, member_count, borrow_intensity)
# and their category preference weights
# ----------------------------------------------------------------------------
AGE_GROUPS = [
    ("Under 13", 8, 12, 14, 0.9),
    ("13-17", 13, 17, 22, 1.1),
    ("18-25", 18, 25, 48, 1.45),
    ("26-35", 26, 35, 36, 1.0),
    ("36-50", 36, 50, 26, 0.85),
    ("51+", 51, 74, 18, 0.95),
]
#            Edu  Tech  Sci  Phil  Fic  Hist  Bus  Psy  SelfDev  Lit
PREFS = {
    "Under 13": [30, 6, 17, 0.5, 38, 5, 0.3, 0.5, 1, 3],
    "13-17":    [27, 19, 15, 2, 22, 6, 1, 2, 3, 5],
    "18-25":    [13, 31, 8, 5, 11, 3, 8, 6, 12, 3],
    "26-35":    [4, 17, 6, 4, 11, 5, 21, 10, 18, 4],
    "36-50":    [3, 7, 8, 7, 11, 18, 15, 15, 9, 7],
    "51+":      [2, 2, 7, 16, 13, 25, 4, 8, 5, 18],
}

FIRST_M = ["Aarav", "Vihaan", "Arjun", "Rohan", "Karthik", "Aditya", "Siddharth", "Rahul", "Nikhil",
           "Pranav", "Varun", "Abhishek", "Manoj", "Suresh", "Ravi", "Ganesh", "Harish", "Kiran",
           "Mohammed", "Imran", "Daniel", "Joseph", "Tejas", "Yash", "Akash", "Vivek", "Naveen",
           "Shreyas", "Darshan", "Prakash", "Rajesh", "Anil", "Venkatesh", "Sandeep", "Ishaan"]
FIRST_F = ["Ananya", "Diya", "Saanvi", "Aditi", "Priya", "Sneha", "Kavya", "Meera", "Pooja",
           "Divya", "Lakshmi", "Shruti", "Nandini", "Bhavya", "Ritu", "Swathi", "Deepa", "Anjali",
           "Fatima", "Ayesha", "Sarah", "Maria", "Riya", "Isha", "Tanvi", "Keerthi", "Harini",
           "Sushma", "Geetha", "Rekha", "Usha", "Vidya", "Neha", "Aishwarya", "Sahana"]
LAST = ["Sharma", "Iyer", "Rao", "Reddy", "Nair", "Kumar", "Patil", "Hegde", "Gowda", "Shetty",
        "Menon", "Pillai", "Joshi", "Kulkarni", "Desai", "Khan", "Fernandes", "D'Souza", "Verma",
        "Gupta", "Bhat", "Naik", "Murthy", "Prasad", "Shenoy", "Kamath", "Agarwal", "Mehta",
        "Banerjee", "Das", "Singh", "Chopra", "Thomas", "George", "Krishnan"]


def sql_str(s):
    """Quote a Python string as an N'' T-SQL literal."""
    return "N'" + s.replace("'", "''") + "'"


def fake_isbn(n):
    """Synthetic ISBN-13 with a valid check digit (979-8-xxxxx). NOT a real book's ISBN."""
    body = f"9798{n:08d}"
    total = sum(int(d) * (1 if i % 2 == 0 else 3) for i, d in enumerate(body))
    check = (10 - total % 10) % 10
    return f"979-8-{n:08d}-{check}"[:17]


def build():
    # ---------------- members ----------------
    members = []           # dicts
    used_names, used_emails = set(), set()
    for label, amin, amax, count, intensity in AGE_GROUPS:
        for _ in range(count):
            while True:
                female = rng.random() < 0.5
                first = rng.choice(FIRST_F if female else FIRST_M)
                last = rng.choice(LAST)
                name = f"{first} {last}"
                if name not in used_names:
                    break
            used_names.add(name)
            base = f"{first.lower()}.{re.sub(r'[^a-z]', '', last.lower())}"
            email = f"{base}@example.com"
            k = 2
            while email in used_emails:
                email = f"{base}{k}@example.com"
                k += 1
            used_emails.add(email)

            age = rng.randint(amin, amax)
            age_days = age * 365 + rng.randint(15, 350)
            # joined between ~26 months ago and 10 days ago; newer members skew recent
            joined_days = (rng.randint(5, 150) if rng.random() < 0.16
                           else int(rng.triangular(150, 790, 420)))
            joined_days = min(joined_days, age_days - 365 * 5)  # nobody joins before age 5
            members.append(dict(name=name, email=email, age_days=age_days,
                                phone=f"+91 00000 {rng.randint(10000, 99999)}",
                                joined_days=max(joined_days, 5), group=label,
                                intensity=intensity, status="Active"))

    rng.shuffle(members)  # mix age groups so MemberIDs look natural

    # Status: ~10% inactive, 2 suspended
    for m in members:
        r = rng.random()
        if r < 0.10:
            m["status"] = "Inactive"
        elif r < 0.115:
            m["status"] = "Suspended"

    # Activity level: Pareto-like so a few "power readers" exist
    for i, m in enumerate(members):
        m["activity"] = min(rng.paretovariate(2.0), 2.6 + rng.uniform(0, 2.0)) * m["intensity"]   # capped so nobody is absurd
    never = rng.sample(range(len(members)), 9)   # members who never borrow (query H)
    for i in never:
        m = members[i]
        m["activity"] = 0
        m["joined_days"] = rng.randint(5, 120)    # mostly recent sign-ups

    # ---------------- books ----------------
    books = []
    n = 1
    for cat, _ in CATEGORIES:
        for (title, author, pub, year, copies) in BOOKS[cat]:
            books.append(dict(title=title, author=author, pub=pub, year=year, copies=copies,
                              cat=cat, isbn=fake_isbn(n),
                              weight=0 if title in NEVER_BORROWED else STAR_BOOKS.get(title, 1.0) * rng.uniform(0.6, 1.3)))
            n += 1
    books_by_cat = {cat: [i for i, b in enumerate(books) if b["cat"] == cat and b["weight"] > 0]
                    for cat, _ in CATEGORIES}
    cat_names = [c for c, _ in CATEGORIES]

    # ---------------- transactions ----------------
    # Month weights: growth over time + exam / holiday seasonality
    def day_weight(days_ago):
        d = REF_TODAY - timedelta(days=days_ago)
        growth = 0.55 + 0.45 * (1 - days_ago / HISTORY_DAYS)
        season = {1: 1.0, 2: 1.15, 3: 1.25, 4: 1.1, 5: 1.25, 6: 1.15, 7: 0.95,
                  8: 0.95, 9: 1.05, 10: 1.0, 11: 1.1, 12: 0.9}[d.month]
        return growth * season

    txs = []
    total_target = 1850
    # A member's share of loans = how keen they are x how long they have been a member
    def span(m):
        return min(m["joined_days"], HISTORY_DAYS) / HISTORY_DAYS
    act_sum = sum(m["activity"] * span(m) for m in members)
    for mi, m in enumerate(members):
        if m["activity"] == 0:
            continue
        n_tx = max(1, round(total_target * m["activity"] * span(m) / act_sum))
        window = min(m["joined_days"], HISTORY_DAYS)
        if m["status"] != "Active":
            lo = 200  # inactive/suspended members stopped borrowing a while ago
        else:
            lo = 1
        if window <= lo:
            window = lo + 30
        candidate_days = list(range(lo, window))
        weights = [day_weight(d) for d in candidate_days]
        days = rng.choices(candidate_days, weights=weights, k=n_tx)
        for d in days:
            cat = rng.choices(cat_names, weights=PREFS[m["group"]])[0]
            pool = books_by_cat[cat]
            bi = rng.choices(pool, weights=[books[i]["weight"] for i in pool])[0]
            txs.append(dict(member=mi, book=bi, issue=d, loan=14))

    # Decide returns. Process chronologically (oldest first) so copy limits hold.
    txs.sort(key=lambda t: -t["issue"])
    open_by_book, open_by_member, open_pairs = {}, {}, set()
    for t in txs:
        keep_days = int(rng.triangular(2, 30, 11))
        if rng.random() < 0.08:
            keep_days += rng.randint(5, 25)      # some late returns
        ret = t["issue"] - keep_days
        t["ret"] = ret if ret >= 0 else None
        if t["ret"] is None and rng.random() < 0.25:
            t["ret"] = rng.randint(0, max(0, t["issue"] - 1))   # some recent loans already back
        # a handful of older loans stay out -> overdue demo
        if t["ret"] is not None and 15 <= t["issue"] <= 45 and rng.random() < 0.10 \
                and members[t["member"]]["status"] == "Active":
            t["ret"] = None
        if t["ret"] is None:
            b, mm = t["book"], t["member"]
            too_many = (open_by_book.get(b, 0) >= books[b]["copies"]
                        or open_by_member.get(mm, 0) >= 4
                        or (mm, b) in open_pairs
                        or members[mm]["status"] != "Active")
            if too_many:
                t["ret"] = rng.randint(0, max(0, t["issue"] - 1))
            else:
                open_by_book[b] = open_by_book.get(b, 0) + 1
                open_by_member[mm] = open_by_member.get(mm, 0) + 1
                open_pairs.add((mm, b))

    # Reindex members so MemberID order follows join date (older members first)
    order = sorted(range(len(members)), key=lambda i: -members[i]["joined_days"])
    new_id = {old: new + 1 for new, old in enumerate(order)}
    members_sorted = [members[i] for i in order]
    txs.sort(key=lambda t: (-t["issue"], new_id[t["member"]]))
    return members_sorted, books, txs, new_id


def chunked(rows, size=900):
    for i in range(0, len(rows), size):
        yield rows[i:i + size]


def render(members, books, txs, new_id):
    out = []
    w = out.append
    w("-- Generated by database/tools/generate_sample_data.py — do not edit by hand.")
    w(f"-- Members: {len(members)}  |  Books: {len(books)}  |  Borrowings: {len(txs)}")
    w("")
    w("-- 6.1 Categories ---------------------------------------------------------")
    w("INSERT INTO dbo.Categories (CategoryName, Description) VALUES")
    w(",\n".join(f"    ({sql_str(c)}, {sql_str(d)})" for c, d in CATEGORIES) + ";")
    w("GO")
    w("")
    w("-- 6.2 Books (real titles, SYNTHETIC ISBNs) --------------------------------")
    w("INSERT INTO dbo.Books (Title, Author, ISBN, CategoryID, Publisher, PublishedYear, TotalCopies) VALUES")
    w(",\n".join(
        f"    ({sql_str(b['title'])}, {sql_str(b['author'])}, '{b['isbn']}', {CAT_INDEX[b['cat']]}, "
        f"{sql_str(b['pub'])}, {b['year']}, {b['copies']})" for b in books) + ";")
    w("GO")
    w("")
    w("-- 6.3 Members (SYNTHETIC people; dates relative to today) -----------------")
    w("CREATE TABLE #SeedMembers (SeedNo INT PRIMARY KEY, FullName NVARCHAR(120), Email NVARCHAR(254),")
    w("                          AgeDays INT, Phone VARCHAR(20), JoinedDaysAgo INT, MemberStatus VARCHAR(10));")
    rows = [f"    ({i + 1}, {sql_str(m['name'])}, {sql_str(m['email'])}, {m['age_days']}, '{m['phone']}', "
            f"{m['joined_days']}, '{m['status']}')" for i, m in enumerate(members)]
    for chunk in chunked(rows):
        w("INSERT INTO #SeedMembers VALUES")
        w(",\n".join(chunk) + ";")
    w("")
    w("DECLARE @Today DATE = CAST(GETDATE() AS DATE);")
    w("INSERT INTO dbo.Members (FullName, Email, DateOfBirth, Phone, JoinedDate, MemberStatus)")
    w("SELECT FullName, Email, DATEADD(DAY, -AgeDays, @Today), Phone, DATEADD(DAY, -JoinedDaysAgo, @Today), MemberStatus")
    w("FROM #SeedMembers ORDER BY SeedNo;   -- ORDER BY makes MemberID = SeedNo")
    w("DROP TABLE #SeedMembers;")
    w("GO")
    w("")
    w("-- 6.4 Borrowing history (SYNTHETIC; dates relative to today) --------------")
    w("CREATE TABLE #SeedTx (SeedNo INT PRIMARY KEY, BookID INT, MemberID INT,")
    w("                     IssueDaysAgo INT, LoanDays INT, ReturnDaysAgo INT NULL);")
    rows = [f"({i + 1},{t['book'] + 1},{new_id[t['member']]},{t['issue']},{t['loan']},"
            f"{'NULL' if t['ret'] is None else t['ret']})" for i, t in enumerate(txs)]
    for chunk in chunked(rows):
        w("INSERT INTO #SeedTx VALUES")
        lines = [", ".join(chunk[j:j + 8]) for j in range(0, len(chunk), 8)]
        w("    " + ",\n    ".join(lines) + ";")
    w("")
    w("DECLARE @Today DATE = CAST(GETDATE() AS DATE);")
    w("INSERT INTO dbo.BookTransactions (BookID, MemberID, IssueDate, DueDate, ReturnDate, TransactionStatus)")
    w("SELECT BookID, MemberID,")
    w("       DATEADD(DAY, -IssueDaysAgo, @Today),")
    w("       DATEADD(DAY, LoanDays - IssueDaysAgo, @Today),")
    w("       CASE WHEN ReturnDaysAgo IS NULL THEN NULL ELSE DATEADD(DAY, -ReturnDaysAgo, @Today) END,")
    w("       CASE WHEN ReturnDaysAgo IS NULL THEN 'Issued' ELSE 'Returned' END")
    w("FROM #SeedTx ORDER BY SeedNo;")
    w("DROP TABLE #SeedTx;")
    w("GO")
    return "\n".join(out)


def main():
    members, books, txs, new_id = build()
    sql = render(members, books, txs, new_id)
    schema = Path(__file__).resolve().parents[1] / "schema.sql"
    text = schema.read_text(encoding="utf-8")
    start, end = "-- <<SAMPLE DATA START>>", "-- <<SAMPLE DATA END>>"
    a, b = text.index(start) + len(start), text.index(end)
    schema.write_text(text[:a] + "\n" + sql + "\n" + text[b:], encoding="utf-8")
    open_loans = sum(1 for t in txs if t["ret"] is None)
    overdue = sum(1 for t in txs if t["ret"] is None and t["issue"] > t["loan"])
    print(f"members={len(members)} books={len(books)} borrowings={len(txs)} "
          f"open={open_loans} overdue={overdue}")


if __name__ == "__main__":
    main()
