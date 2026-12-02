/* =========================================================================
   Transaction History — every borrowing ever made, server-side paging.
   ========================================================================= */
window.Pages = window.Pages || {};

Pages.transactions = {
  title: "Transaction History",
  f: { status: "", search: "", from: "", to: "", category: "", page: 1, pageSize: 25 },

  async render(root) {
    root.innerHTML = `
      <div class="page-head">
        <div><h1>Transaction history</h1><p>The complete borrowing log. Returned loans are kept forever — they are the source of all analytics.</p></div>
        <div class="actions"><button class="btn btn-light-x" id="tExport"><i class="bi bi-download"></i> Export CSV</button></div>
      </div>
      <div class="card-x filterbar">
        <div class="f search"><label>Search</label><i class="bi bi-search" style="top:auto;bottom:10px;transform:none"></i>
          <input class="form-control" id="tSearch" placeholder="Book, member or loan #" value="${UI.esc(this.f.search)}"></div>
        <div class="f"><label>Status</label><select class="form-select" id="tStatus">
          <option value="">All</option><option>Issued</option><option>Overdue</option><option>Returned</option></select></div>
        <div class="f"><label>Category</label><select class="form-select" id="tCat">${await UI.categoryOptions()}</select></div>
        <div class="f"><label>Issued from</label><input type="date" class="form-control" id="tFrom" value="${this.f.from}"></div>
        <div class="f"><label>Issued to</label><input type="date" class="form-control" id="tTo" value="${this.f.to}"></div>
      </div>
      <div class="card-x"><div class="table-wrap" id="tTable">${UI.skeleton(500)}</div><div class="pager" id="tPager"></div></div>`;

    UI.$("#tStatus").value = this.f.status;
    UI.$("#tCat").value = this.f.category;
    const set = (k) => (e) => { this.f[k] = e.target.value; this.f.page = 1; this.load(); };
    UI.$("#tSearch").oninput = UI.debounce(set("search"), 250);
    UI.$("#tStatus").onchange = set("status");
    UI.$("#tCat").onchange = set("category");
    UI.$("#tFrom").onchange = set("from");
    UI.$("#tTo").onchange = set("to");
    UI.$("#tExport").onclick = () => { window.location.href = API.exportUrl("transactions", this.f); };
    await this.load();
  },

  async load() {
    const d = await API.get("/api/transactions", this.f);
    UI.$("#tTable").innerHTML = d.rows.length ? `<table class="table-x">
      <thead><tr><th>Loan #</th><th>Book</th><th>Member</th><th>Age group*</th><th>Issued</th><th>Due</th><th>Returned</th><th>Status</th></tr></thead>
      <tbody>${d.rows.map((r) => `<tr>
        <td class="num text-secondary">#${r.TransactionID}</td>
        <td><div class="cell-main">${UI.esc(r.Title)}</div><div class="cell-sub">${UI.esc(r.CategoryName)}</div></td>
        <td><a href="#" onclick="event.preventDefault();Pages.members.openProfile(${r.MemberID})">${UI.esc(r.MemberName)}</a></td>
        <td><span class="chip"><span class="sw" style="background:${Charts.ageColor(r.AgeGroup)}"></span>${UI.age(r.AgeGroup)}</span></td>
        <td class="num">${UI.date(r.IssueDate)}</td>
        <td class="num">${UI.date(r.DueDate)}</td>
        <td class="num">${r.ReturnDate ? UI.date(r.ReturnDate) : "–"}</td>
        <td>${UI.statusChip(r.EffectiveStatus)}${r.DaysOverdue ? `<div class="cell-sub">${r.DaysOverdue} day${r.DaysOverdue === 1 ? "" : "s"} late</div>` : ""}</td>
      </tr>`).join("")}</tbody></table>` : UI.empty("No transactions match these filters.", "bi-clock-history");

    const pages = Math.max(1, Math.ceil(d.total / d.pageSize));
    const from = d.total ? (d.page - 1) * d.pageSize + 1 : 0;
    UI.$("#tPager").innerHTML = `
      <span>Showing <b>${UI.num(from)}–${UI.num(Math.min(d.total, d.page * d.pageSize))}</b> of <b>${UI.num(d.total)}</b> · *age when borrowed</span>
      <div class="ms-auto">
        <button class="btn btn-light-x btn-sm" id="pPrev" ${d.page <= 1 ? "disabled" : ""}><i class="bi bi-chevron-left"></i></button>
        <span class="align-self-center px-2">Page ${d.page} / ${pages}</span>
        <button class="btn btn-light-x btn-sm" id="pNext" ${d.page >= pages ? "disabled" : ""}><i class="bi bi-chevron-right"></i></button>
      </div>`;
    UI.$("#pPrev").onclick = () => { this.f.page--; this.load(); };
    UI.$("#pNext").onclick = () => { this.f.page++; this.load(); };
  },
};
