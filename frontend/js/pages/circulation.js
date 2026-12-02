/* =========================================================================
   Issue & Return — calls the stored procedures usp_IssueBook / usp_ReturnBook.
   The library rules (active member, max 5 loans, no overdue books, copy
   available) are enforced inside SQL Server; errors are shown as messages.
   ========================================================================= */
window.Pages = window.Pages || {};

Pages.circulation = {
  title: "Issue & Return",
  search: "",

  async render(root, params = {}) {
    root.innerHTML = `
      <div class="page-head">
        <div><h1>Issue &amp; return</h1><p>Lend books to members and check them back in. Analytics update immediately after each transaction.</p></div>
      </div>
      <div class="grid g-4 mb-20" id="cStats">${Array(4).fill(`<div class="card-x">${UI.skeleton(100)}</div>`).join("")}</div>
      <div class="grid g-5-7">
        <div class="card-x align-self-start">
          <div class="card-h"><span class="kpi-icon"><i class="bi bi-box-arrow-up-right"></i></span><div><h3>Issue a book</h3><div class="sub">Rules are checked by usp_IssueBook in SQL Server</div></div></div>
          <form class="card-b" id="issueForm" autocomplete="off">
            <label class="form-label">Member</label>
            <input class="form-control" id="iMember" list="memberList" placeholder="Start typing a name or member ID…">
            <datalist id="memberList"></datalist>
            <div id="iMemberInfo"></div>

            <label class="form-label mt-3">Book</label>
            <input class="form-control" id="iBook" list="bookList" placeholder="Start typing a title…">
            <datalist id="bookList"></datalist>
            <div id="iBookInfo"></div>

            <div class="row g-3 mt-1">
              <div class="col-6"><label class="form-label">Loan period</label>
                <select class="form-select" id="iDays"><option value="7">7 days</option><option value="14" selected>14 days</option><option value="21">21 days</option><option value="30">30 days</option></select></div>
              <div class="col-6"><label class="form-label">Due date</label><input class="form-control" id="iDue" disabled></div>
            </div>
            <div class="text-danger small mt-3" id="iError"></div>
            <button class="btn btn-primary w-100 mt-3" id="iSubmit" type="submit"><i class="bi bi-check2-circle"></i> Issue book</button>
          </form>
        </div>

        <div class="card-x">
          <div class="card-h"><span class="kpi-icon amber"><i class="bi bi-box-arrow-in-down-left"></i></span><div><h3>Books on loan</h3><div class="sub">Overdue loans are listed first</div></div>
            <div class="tools search"><i class="bi bi-search"></i><input class="form-control form-control-sm" id="lSearch" placeholder="Book, member or loan #" style="min-width:220px" value="${UI.esc(this.search)}"></div></div>
          <div class="card-b flush"><div class="table-wrap tall" id="loanTable">${UI.skeleton(400)}</div></div>
        </div>
      </div>`;

    this.bindIssue(params.member);
    UI.$("#lSearch").oninput = UI.debounce((e) => { this.search = e.target.value; this.loadLoans(); }, 250);
    await Promise.all([this.loadLookups(params.member), this.loadLoans()]);
  },

  async loadLookups(preselect) {
    const [members, books] = await Promise.all([API.get("/api/members/lookup"), API.get("/api/books/lookup")]);
    this.members = members; this.books = books;
    UI.$("#memberList").innerHTML = members.map((m) => `<option value="${UI.esc(m.FullName)} · #${m.MemberID}">${UI.age(m.AgeGroup)} · ${m.CurrentlyIssued} on loan</option>`).join("");
    UI.$("#bookList").innerHTML = books.map((b) => `<option value="${UI.esc(b.Title)} · #${b.BookID}">${UI.esc(b.Author)} · ${b.CopiesAvailable}/${b.TotalCopies} available</option>`).join("");
    if (preselect) {
      const m = members.find((x) => x.MemberID == preselect);
      if (m) { UI.$("#iMember").value = `${m.FullName} · #${m.MemberID}`; this.showMember(); }
    }
  },

  idFrom(text) { const m = /#(\d+)\s*$/.exec(text || ""); return m ? Number(m[1]) : null; },

  showMember() {
    const id = this.idFrom(UI.$("#iMember").value);
    const m = (this.members || []).find((x) => x.MemberID === id);
    UI.$("#iMemberInfo").innerHTML = m ? `<div class="member-summary">${UI.avatar(m.MemberID, m.FullName)}
      <div><div class="fw-semibold">${UI.esc(m.FullName)}</div><div class="hint">${UI.age(m.AgeGroup)} · ${m.CurrentlyIssued} of 5 books on loan</div></div>
      <div class="ms-auto">${m.OverdueCount ? `<span class="status bad"><i class="bi bi-exclamation-triangle-fill"></i>${m.OverdueCount} overdue</span>` : `<span class="status ok"><i class="bi bi-check-circle-fill"></i>Can borrow</span>`}</div></div>` : "";
  },
  showBook() {
    const id = this.idFrom(UI.$("#iBook").value);
    const b = (this.books || []).find((x) => x.BookID === id);
    UI.$("#iBookInfo").innerHTML = b ? `<div class="member-summary"><span class="kpi-icon violet" style="width:34px;height:34px"><i class="bi bi-book"></i></span>
      <div><div class="fw-semibold">${UI.esc(b.Title)}</div><div class="hint">${UI.esc(b.Author)} · ${UI.esc(b.CategoryName)}</div></div>
      <div class="ms-auto"><span class="status ok">${b.CopiesAvailable}/${b.TotalCopies} on shelf</span></div></div>` : "";
  },

  bindIssue() {
    const due = () => {
      const d = new Date(); d.setDate(d.getDate() + Number(UI.$("#iDays").value));
      UI.$("#iDue").value = UI.date(UI.iso(d));
    };
    due();
    UI.$("#iDays").onchange = due;
    UI.$("#iMember").oninput = () => this.showMember();
    UI.$("#iBook").oninput = () => this.showBook();
    UI.$("#issueForm").onsubmit = async (e) => {
      e.preventDefault();
      const MemberID = this.idFrom(UI.$("#iMember").value);
      const BookID = this.idFrom(UI.$("#iBook").value);
      UI.$("#iError").textContent = "";
      if (!MemberID || !BookID) { UI.$("#iError").textContent = "Pick a member and a book from the suggestions."; return; }
      const btn = UI.$("#iSubmit"); btn.disabled = true;
      try {
        const t = await API.post("/api/transactions/issue", { MemberID, BookID, LoanDays: UI.$("#iDays").value });
        UI.toast(`Issued (loan #${t.TransactionID}) · due ${UI.date(t.DueDate)}`);
        UI.$("#iBook").value = ""; UI.$("#iBookInfo").innerHTML = "";
        await Promise.all([this.loadLookups(), this.loadLoans()]);
        this.showMember();
        App.refreshBadges();
      } catch (err) {
        UI.$("#iError").textContent = err.message;
      } finally { btn.disabled = false; }
    };
  },

  async loadLoans() {
    const data = await API.get("/api/transactions", { status: "Open", search: this.search, pageSize: 500 });
    const rows = data.rows;
    const today = new Date(); today.setHours(0, 0, 0, 0);
    const soon = rows.filter((r) => r.EffectiveStatus === "Issued" && (new Date(r.DueDate + "T00:00:00") - today) / 864e5 <= 3).length;
    const overdue = rows.filter((r) => r.EffectiveStatus === "Overdue").length;
    if (!this.search) {
      const summary = await API.get("/api/dashboard/summary");
      UI.$("#cStats").innerHTML = [
        ["bi-box-arrow-up-right", "amber", "On loan now", summary.CurrentlyIssued],
        ["bi-exclamation-triangle", "red", "Overdue", overdue],
        ["bi-alarm", "", "Due within 3 days", soon],
        ["bi-journal-check", "green", "Copies on the shelf", summary.TotalCopies - summary.CurrentlyIssued],
      ].map(([i, t, l, v]) => `<div class="card-x kpi"><div class="kpi-icon ${t}"><i class="bi ${i}"></i></div><div class="kpi-label">${l}</div><div class="kpi-value">${UI.num(v)}</div></div>`).join("");
    }
    UI.$("#loanTable").innerHTML = rows.length ? `<table class="table-x">
      <thead><tr><th>Loan</th><th>Book</th><th>Member</th><th>Due</th><th>Status</th><th></th></tr></thead>
      <tbody>${rows.map((r) => `<tr>
        <td class="num text-secondary">#${r.TransactionID}<div class="cell-sub">${UI.date(r.IssueDate)}</div></td>
        <td><div class="cell-main">${UI.esc(r.Title)}</div><div class="cell-sub">${UI.esc(r.CategoryName)}</div></td>
        <td><a href="#" onclick="event.preventDefault();Pages.members.openProfile(${r.MemberID})">${UI.esc(r.MemberName)}</a></td>
        <td class="num">${UI.date(r.DueDate)}</td>
        <td>${UI.statusChip(r.EffectiveStatus)}${r.DaysOverdue ? `<div class="cell-sub">${r.DaysOverdue} day${r.DaysOverdue === 1 ? "" : "s"} late</div>` : ""}</td>
        <td class="r"><button class="btn btn-light-x btn-sm" data-return="${r.TransactionID}"><i class="bi bi-box-arrow-in-down-left"></i> Return</button></td>
      </tr>`).join("")}</tbody></table>` : UI.empty(this.search ? "No open loans match your search." : "No books are on loan right now.", "bi-check2-all");

    UI.$$("[data-return]").forEach((b) => b.onclick = async () => {
      b.disabled = true;
      try {
        const r = await API.post(`/api/transactions/${b.dataset.return}/return`);
        UI.toast(r.DaysLate ? `Returned · ${r.DaysLate} day${r.DaysLate === 1 ? "" : "s"} late` : "Returned on time");
        await Promise.all([this.loadLoans(), this.loadLookups()]);
        this.showMember();
        App.refreshBadges();
      } catch (err) { UI.toast(err.message, "err"); b.disabled = false; }
    });
  },
};
