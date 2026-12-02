/* =========================================================================
   Members — searchable directory, add/edit, and the member profile drawer.
   Email is shown here (an admin page) but never in analytics charts.
   ========================================================================= */
window.Pages = window.Pages || {};

Pages.members = {
  title: "Members",
  f: { search: "", status: "", ageGroup: "" },

  async render(root) {
    root.innerHTML = `
      <div class="page-head">
        <div><h1>Member intelligence</h1><p>Every registered member with their reading profile. Click a member to open their profile.</p></div>
        <div class="actions"><button class="btn btn-primary" id="addMember"><i class="bi bi-person-plus"></i> Add member</button></div>
      </div>
      <div class="card-x filterbar">
        <div class="f search"><label>Search</label><i class="bi bi-search" style="top:auto;bottom:10px;transform:none"></i>
          <input class="form-control" id="mSearch" placeholder="Name, email or member ID" value="${UI.esc(this.f.search)}"></div>
        <div class="f"><label>Status</label><select class="form-select" id="mStatus">
          <option value="">All statuses</option><option>Active</option><option>Inactive</option><option>Suspended</option></select></div>
        <div class="f"><label>Age group</label><select class="form-select" id="mAge">
          <option value="">All ages</option>${UI.AGE_GROUPS.map((g) => `<option value="${g}">${UI.age(g)}</option>`).join("")}</select></div>
        <div class="ms-auto hint align-self-center" id="mCount"></div>
      </div>
      <div class="card-x"><div class="table-wrap tall" id="mTable">${UI.skeleton(400)}</div></div>`;

    UI.$("#mStatus").value = this.f.status;
    UI.$("#mAge").value = this.f.ageGroup;
    UI.$("#mSearch").oninput = UI.debounce((e) => { this.f.search = e.target.value; this.load(); }, 250);
    UI.$("#mStatus").onchange = (e) => { this.f.status = e.target.value; this.load(); };
    UI.$("#mAge").onchange = (e) => { this.f.ageGroup = e.target.value; this.load(); };
    UI.$("#addMember").onclick = () => this.edit();
    await this.load();
  },

  async load() {
    const rows = await API.get("/api/members", this.f);
    UI.$("#mCount").textContent = `${rows.length} member${rows.length === 1 ? "" : "s"}`;
    UI.$("#mTable").innerHTML = rows.length ? `<table class="table-x">
      <thead><tr><th>Member</th><th>Age</th><th>Member since</th><th class="r">Books borrowed</th><th>Favourite category</th><th class="r">On loan</th><th>Status</th><th></th></tr></thead>
      <tbody>${rows.map((m) => `<tr class="clickable" data-id="${m.MemberID}">
        <td><div class="who">${UI.avatar(m.MemberID, m.FullName)}<div><div class="cell-main">${UI.esc(m.FullName)}</div><div class="cell-sub">${UI.esc(m.Email)}</div></div></div></td>
        <td><div class="num fw-semibold">${m.Age}</div><div class="cell-sub">${UI.age(m.AgeGroup)}</div></td>
        <td>${UI.date(m.JoinedDate)}</td>
        <td class="r num"><b>${UI.num(m.TotalBorrowed)}</b></td>
        <td>${m.FavouriteCategory ? `<span class="chip"><span class="sw" style="background:${Charts.catColor(m.FavouriteCategory)}"></span>${UI.esc(m.FavouriteCategory)}</span>` : `<span class="hint">Not borrowed yet</span>`}</td>
        <td class="r num">${m.CurrentlyIssued ? `${m.CurrentlyIssued}${m.OverdueCount ? ` <span class="status bad ms-1"><i class="bi bi-exclamation-triangle-fill"></i>${m.OverdueCount} overdue</span>` : ""}` : `<span class="hint">0</span>`}</td>
        <td>${UI.statusChip(m.MemberStatus)}</td>
        <td class="r"><button class="btn btn-ghost btn-icon btn-sm" data-edit="${m.MemberID}" title="Edit"><i class="bi bi-pencil"></i></button></td>
      </tr>`).join("")}</tbody></table>` : UI.empty("No members match these filters.", "bi-people");

    this.rows = rows;
    UI.$$("#mTable tr[data-id]").forEach((tr) => tr.onclick = (e) => {
      const edit = e.target.closest("[data-edit]");
      if (edit) { e.stopPropagation(); this.edit(rows.find((r) => r.MemberID == edit.dataset.edit)); return; }
      this.openProfile(Number(tr.dataset.id));
    });
  },

  edit(m) {
    const isNew = !m;
    UI.form({
      title: isNew ? "Add member" : `Edit ${m.FullName}`,
      submitLabel: isNew ? "Add member" : "Save changes",
      values: m || { MemberStatus: "Active", JoinedDate: UI.iso(new Date()) },
      fields: [
        { name: "FullName", label: "Full name", required: true, col: 12 },
        { name: "Email", label: "Email", type: "email", required: true, help: "Used only for library administration." },
        { name: "Phone", label: "Phone", placeholder: "+91 98xxx xxxxx" },
        { name: "DateOfBirth", label: "Date of birth", type: "date", required: true, help: "Age and age group are calculated from this." },
        { name: "JoinedDate", label: "Member since", type: "date", required: true },
        { name: "MemberStatus", label: "Status", type: "select", options: ["Active", "Inactive", "Suspended"].map((s) => ({ value: s, label: s })) },
      ],
      onSubmit: async (v) => {
        if (isNew) await API.post("/api/members", v);
        else await API.put(`/api/members/${m.MemberID}`, v);
        UI.toast(isNew ? "Member added" : "Member updated");
        App.refreshBadges();
        if (App.route === "members") this.load();
        if (!isNew && this._openId === m.MemberID) this.openProfile(m.MemberID);
      },
    });
  },

  async remove(m) {
    const ok = await UI.confirm({ title: `Delete ${m.FullName}?`, text: "Members with borrowing history cannot be deleted (their history powers the analytics); set them to Inactive instead." });
    if (!ok) return;
    try {
      await API.del(`/api/members/${m.MemberID}`);
      UI.toast("Member deleted");
      bootstrap.Offcanvas.getOrCreateInstance("#profileDrawer").hide();
      if (App.route === "members") this.load();
    } catch (err) { UI.toast(err.message, "err"); }
  },

  /* ---------------- profile drawer ---------------- */
  async openProfile(id) {
    this._openId = id;
    const drawer = bootstrap.Offcanvas.getOrCreateInstance("#profileDrawer");
    UI.$("#profileHead").innerHTML = UI.skeleton(60);
    UI.$("#profileBody").innerHTML = UI.skeleton(400);
    drawer.show();
    let p;
    try { p = await API.get(`/api/members/${id}`); } catch (err) { UI.$("#profileBody").innerHTML = UI.errorPanel(err); return; }
    const m = p.member;

    UI.$("#profileHead").innerHTML = `
      <div class="d-flex align-items-center gap-3">
        ${UI.avatar(m.MemberID, m.FullName, 52)}
        <div><div class="fs-5 fw-bold">${UI.esc(m.FullName)}</div>
          <div class="text-secondary small">Member #${m.MemberID} · ${m.Age} years (${UI.age(m.AgeGroup)}) · since ${UI.date(m.JoinedDate)}</div>
          <div class="mt-1">${UI.statusChip(m.MemberStatus)}</div></div>
      </div>`;

    const history = p.history;
    UI.$("#profileBody").innerHTML = `
      <div class="grid g-3 mb-3" style="gap:12px">
        <div class="agecard"><div class="small-caps">Borrowed</div><div class="fs-4 fw-bold num">${UI.num(m.TotalBorrowed)}</div></div>
        <div class="agecard"><div class="small-caps">On loan</div><div class="fs-4 fw-bold num">${UI.num(m.CurrentlyIssued)}${m.OverdueCount ? ` <span class="status bad fs-6">${m.OverdueCount} overdue</span>` : ""}</div></div>
        <div class="agecard"><div class="small-caps">Favourite</div><div class="fw-bold mt-1">${UI.esc(m.FavouriteCategory || "–")}</div></div>
      </div>
      <div class="d-flex gap-2 mb-4 flex-wrap">
        <a class="btn btn-primary btn-sm" href="#/circulation?member=${m.MemberID}" data-bs-dismiss="offcanvas"><i class="bi bi-plus-lg"></i> Issue a book</a>
        <button class="btn btn-light-x btn-sm" id="pEdit"><i class="bi bi-pencil"></i> Edit details</button>
        <button class="btn btn-ghost btn-sm text-danger ms-auto" id="pDelete"><i class="bi bi-trash"></i> Delete</button>
      </div>
      <div class="small-caps mb-1">Contact (admin only)</div>
      <div class="mb-4 text-secondary small"><i class="bi bi-envelope me-1"></i>${UI.esc(m.Email)} ${m.Phone ? `<span class="ms-3"><i class="bi bi-telephone me-1"></i>${UI.esc(m.Phone)}</span>` : ""}</div>

      <h6 class="fw-bold">Category preferences</h6>
      ${p.categories.length ? `<div class="chart-box sm mb-4" style="height:${Math.max(120, p.categories.length * 30)}px"><canvas id="pCats"></canvas></div>` : `<div class="hint mb-4">No borrowings yet.</div>`}

      <h6 class="fw-bold">Borrowing history <span class="text-secondary fw-normal">(${history.length})</span></h6>
      ${history.length ? `<div class="card-x" style="box-shadow:none"><div class="table-wrap" style="max-height:420px"><table class="table-x">
        <thead><tr><th>Book</th><th>Issued</th><th>Returned</th><th>Status</th></tr></thead>
        <tbody>${history.map((h) => `<tr>
          <td><div class="cell-main">${UI.esc(h.Title)}</div><div class="cell-sub">${UI.esc(h.CategoryName)}</div></td>
          <td class="num">${UI.date(h.IssueDate)}</td>
          <td class="num">${h.ReturnDate ? UI.date(h.ReturnDate) : `<span class="hint">due ${UI.date(h.DueDate)}</span>`}</td>
          <td>${UI.statusChip(h.EffectiveStatus)}${h.DaysOverdue ? `<div class="cell-sub">${h.DaysOverdue} day${h.DaysOverdue === 1 ? "" : "s"} late</div>` : ""}</td></tr>`).join("")}
        </tbody></table></div></div>` : UI.empty("This member hasn't borrowed anything yet.", "bi-book")}`;

    if (p.categories.length) {
      const old = Chart.getChart(UI.$("#pCats")); if (old) old.destroy();
      new Chart(UI.$("#pCats"), {
        type: "bar",
        data: { labels: p.categories.map((c) => c.CategoryName),
          datasets: [{ data: p.categories.map((c) => c.Borrowings), backgroundColor: p.categories.map((c) => Charts.catColor(c.CategoryName)), maxBarThickness: 14 }] },
        options: { indexAxis: "y", scales: { x: Charts.axisY, y: Charts.axisNoGrid },
          interaction: { mode: "nearest", intersect: true },
          plugins: { tooltip: { callbacks: { label: (c) => ` ${c.raw} borrowings · ${p.categories[c.dataIndex].Share}%` } } } },
      });
    }
    UI.$("#pEdit").onclick = () => this.edit(m);
    UI.$("#pDelete").onclick = () => this.remove(m);
  },
};
