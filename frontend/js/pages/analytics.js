/* =========================================================================
   Reading Analytics — sections A–F from the project brief.
   All sections share one filter state (date range + category).
   ========================================================================= */
window.Pages = window.Pages || {};

Pages.analytics = {
  title: "Reading Analytics",
  f: { from: "", to: "", category: "" },
  hmMode: "count",       // count | share
  hmView: "heatmap",     // heatmap | bars
  trendView: "stacked",  // stacked | lines
  bookAge: "",

  params() { return { ...this.f }; },

  async render(root) {
    const catOptions = await UI.categoryOptions();
    root.innerHTML = `
      <div class="page-head">
        <div><h1>Reading analytics</h1><p>Reading preferences across age groups, categories and time. Age = reader's age when they borrowed.</p></div>
        <div class="actions">
          <div class="dropdown">
            <button class="btn btn-light-x dropdown-toggle" data-bs-toggle="dropdown"><i class="bi bi-download"></i> Export CSV</button>
            <ul class="dropdown-menu dropdown-menu-end shadow-sm" id="exportMenu">
              ${[["age-groups", "A · Preferences by age group"], ["categories", "B · Popular categories"], ["heatmap", "C · Age group × category"],
                ["top-books", "D · Most popular books"], ["top-books-by-age", "D · Top books per age group"], ["monthly-trends", "F · Monthly trends"],
                ["frequent-borrowers", "Frequent borrowers"]].map(([k, l]) => `<li><a class="dropdown-item" data-export="${k}" href="#">${l}</a></li>`).join("")}
            </ul>
          </div>
        </div>
      </div>

      <div class="card-x filterbar">
        <div class="f"><label>From</label><input type="date" class="form-control" id="fFrom" value="${this.f.from}"></div>
        <div class="f"><label>To</label><input type="date" class="form-control" id="fTo" value="${this.f.to}"></div>
        <div class="f"><label>Category</label><select class="form-select" id="fCat">${catOptions}</select></div>
        <div class="f"><label>Quick range</label>
          <div class="seg" id="fQuick">${[["3", "3M"], ["6", "6M"], ["12", "12M"], ["", "All time"]].map(([v, l]) => `<button data-m="${v}">${l}</button>`).join("")}</div></div>
        <button class="btn btn-ghost ms-auto" id="fReset"><i class="bi bi-x-circle"></i> Reset</button>
      </div>

      <div class="card-x mb-20">
        <div class="card-h"><span class="section-letter">A</span><div><h3>Reading preferences by age group</h3><div class="sub">Most borrowed categories for each age group</div></div></div>
        <div class="card-b"><div class="grid g-3" id="secA">${UI.skeleton(160)}</div></div>
      </div>

      <div class="card-x mb-20">
        <div class="card-h"><span class="section-letter">C</span><div><h3>Age group versus book category</h3><div class="sub">Click a cell to see which books drive it</div></div>
          <div class="tools">
            <div class="seg" id="hmView"><button data-v="heatmap">Heatmap</button><button data-v="bars">Grouped bars</button></div>
            <div class="seg" id="hmMode"><button data-v="count">Count</button><button data-v="share">% of age group</button></div>
          </div></div>
        <div class="card-b">
          <div id="secC">${UI.skeleton(330)}</div>
          <div id="secCDetail" class="card-x mt-3" style="box-shadow:none;background:var(--surface-2)">
            <div class="p-3"><div class="small-caps mb-1">Cell details</div><div class="text-secondary small">Select a cell in the heatmap to list the top books for that age group and category.</div></div>
          </div>
        </div>
      </div>

      <div class="grid g-7-5 mb-20">
        <div class="card-x">
          <div class="card-h"><span class="section-letter">B</span><div><h3>Most popular book categories</h3><div class="sub">Borrowings, share of total and unique readers</div></div></div>
          <div class="card-b flush" id="secB">${UI.skeleton(300)}</div>
        </div>
        <div class="card-x">
          <div class="card-h"><span class="section-letter">E</span><div><h3>Reader demographics</h3><div class="sub">Members by current age group</div></div></div>
          <div class="card-b"><div class="chart-box sm"><canvas id="eAge"></canvas></div>
            <div class="grid g-2 mt-3" id="eStatus"></div></div>
        </div>
      </div>

      <div class="card-x mb-20">
        <div class="card-h"><span class="section-letter">D</span><div><h3>Most popular books</h3><div class="sub">Filter by age group to see what each generation reads</div></div>
          <div class="tools"><div class="seg" id="bookAge">${["", ...UI.AGE_GROUPS].map((g) => `<button data-g="${g}">${g ? UI.age(g) : "All ages"}</button>`).join("")}</div></div></div>
        <div class="card-b flush" id="secD">${UI.skeleton(300)}</div>
      </div>

      <div class="card-x mb-20">
        <div class="card-h"><span class="section-letter">D</span><div><h3>Top 3 books within each age group</h3><div class="sub">ROW_NUMBER() OVER (PARTITION BY AgeGroup …)</div></div></div>
        <div class="card-b"><div class="grid g-3" id="secD2">${UI.skeleton(200)}</div></div>
      </div>

      <div class="card-x mb-20">
        <div class="card-h"><span class="section-letter">F</span><div><h3>Monthly reading trends</h3><div class="sub">Borrowings by month and category · the current month is still in progress</div></div>
          <div class="tools"><div class="seg" id="trendView"><button data-v="stacked">Stacked</button><button data-v="lines">Lines</button></div></div></div>
        <div class="card-b"><div id="fLegend"></div><div class="chart-box lg"><canvas id="fChart"></canvas></div></div>
      </div>

      <div class="card-x">
        <div class="card-h"><span class="section-letter">E</span><div><h3>New members by month</h3><div class="sub">Last 24 months (not affected by filters)</div></div></div>
        <div class="card-b"><div class="chart-box sm"><canvas id="eNew"></canvas></div></div>
      </div>`;

    UI.$("#fCat").value = this.f.category;
    this.bindFilters();
    this.syncSegs();
    await this.load();
  },

  bindFilters() {
    const reload = () => { this.load(); };
    UI.$("#fFrom").onchange = (e) => { this.f.from = e.target.value; this.syncSegs(); reload(); };
    UI.$("#fTo").onchange = (e) => { this.f.to = e.target.value; this.syncSegs(); reload(); };
    UI.$("#fCat").onchange = (e) => { this.f.category = e.target.value; reload(); };
    UI.$$("#fQuick button").forEach((b) => b.onclick = () => {
      this.f.from = b.dataset.m ? UI.monthsAgo(Number(b.dataset.m) - 1) : "";
      this.f.to = "";
      UI.$("#fFrom").value = this.f.from; UI.$("#fTo").value = "";
      this.syncSegs(); reload();
    });
    UI.$("#fReset").onclick = () => {
      this.f = { from: "", to: "", category: "" };
      UI.$("#fFrom").value = ""; UI.$("#fTo").value = ""; UI.$("#fCat").value = "";
      this.syncSegs(); reload();
    };
    UI.$$("#hmView button").forEach((b) => b.onclick = () => { this.hmView = b.dataset.v; this.syncSegs(); this.drawHeatmap(); });
    UI.$$("#hmMode button").forEach((b) => b.onclick = () => { this.hmMode = b.dataset.v; this.syncSegs(); this.drawHeatmap(); });
    UI.$$("#trendView button").forEach((b) => b.onclick = () => { this.trendView = b.dataset.v; this.syncSegs(); this.drawTrends(); });
    UI.$$("#bookAge button").forEach((b) => b.onclick = () => { this.bookAge = b.dataset.g; this.syncSegs(); this.loadBooks(); });
    UI.$$("#exportMenu [data-export]").forEach((a) => a.onclick = (e) => {
      e.preventDefault();
      window.location.href = API.exportUrl(a.dataset.export, this.params());
    });
  },

  syncSegs() {
    const quick = !this.f.to && (this.f.from === "" ? "" :
      ["3", "6", "12"].find((m) => UI.monthsAgo(Number(m) - 1) === this.f.from));
    UI.$$("#fQuick button").forEach((b) => b.classList.toggle("on", quick !== undefined && quick !== false && b.dataset.m === quick));
    UI.$$("#hmView button").forEach((b) => b.classList.toggle("on", b.dataset.v === this.hmView));
    UI.$$("#hmMode button").forEach((b) => b.classList.toggle("on", b.dataset.v === this.hmMode));
    UI.$$("#trendView button").forEach((b) => b.classList.toggle("on", b.dataset.v === this.trendView));
    UI.$$("#bookAge button").forEach((b) => b.classList.toggle("on", b.dataset.g === this.bookAge));
  },

  async load() {
    Charts.destroyAll();
    const p = this.params();
    try {
      const [ages, cats, hm, byAge, trends, demo] = await Promise.all([
        API.get("/api/analytics/age-groups", p),
        API.get("/api/analytics/categories", p),
        API.get("/api/analytics/heatmap", p),
        API.get("/api/analytics/top-books-by-age", p),
        API.get("/api/analytics/monthly-trends", p),
        API.get("/api/analytics/demographics"),
      ]);
      this.hm = hm; this.trends = trends;
      this.drawAgeCards(ages);
      this.drawCategories(cats);
      this.drawHeatmap();
      this.drawTopByAge(byAge);
      this.drawTrends();
      this.drawDemographics(demo);
      await this.loadBooks();
    } catch (err) {
      UI.toast(err.message, "err");
    }
  },

  /* ---------------- A ---------------- */
  drawAgeCards(rows) {
    UI.$("#secA").innerHTML = rows.map((g) => {
      const top = g.topCategories[0];
      return `<div class="agecard">
        <div class="ag-top"><span class="ag-swatch" style="background:${Charts.ageColor(g.ageGroup)}"></span>
          <span class="ag-name">${UI.age(g.ageGroup)}</span>
          <span class="ag-meta">${UI.num(g.borrowings)} borrowings · ${UI.num(g.uniqueReaders)} readers</span></div>
        ${top ? `<div class="ag-fav">${UI.esc(top.category)}</div>
          <div class="ag-share">${UI.pct(g.topShare)} of this group's borrowings · ${g.perReader} per reader</div>
          <ul class="ag-list">${g.topCategories.slice(1).map((c, i) =>
            `<li><span>${i + 2}. ${UI.esc(c.category)}</span><b class="num">${UI.num(c.borrowings)}</b></li>`).join("")}</ul>`
          : `<div class="ag-fav text-secondary">No borrowings</div><div class="ag-share">Nothing in this period</div>`}
      </div>`;
    }).join("");
  },

  /* ---------------- B ---------------- */
  drawCategories(rows) {
    const max = Math.max(1, ...rows.map((r) => r.SharePct || 0));
    UI.$("#secB").innerHTML = `<div class="table-wrap"><table class="table-x">
      <thead><tr><th>#</th><th>Category</th><th class="r">Borrowings</th><th>Share of total</th><th class="r">Unique readers</th></tr></thead>
      <tbody>${rows.map((r, i) => `<tr>
        <td class="text-secondary num">${i + 1}</td>
        <td><span class="chip"><span class="sw" style="background:${Charts.catColor(r.CategoryName)}"></span>${UI.esc(r.CategoryName)}</span></td>
        <td class="r num"><b>${UI.num(r.Borrowings)}</b></td>
        <td><div class="d-flex align-items-center gap-2"><div class="share-bar flex-grow-1"><span style="width:${(100 * (r.SharePct || 0)) / max}%"></span></div><span class="num" style="min-width:44px;text-align:right">${UI.pct(r.SharePct || 0)}</span></div></td>
        <td class="r num">${UI.num(r.UniqueReaders)}</td></tr>`).join("")}</tbody></table></div>`;
  },

  /* ---------------- C ---------------- */
  drawHeatmap() {
    const h = this.hm;
    const box = UI.$("#secC");
    if (!h) return;
    const totals = h.values.map((row) => row.reduce((a, b) => a + b, 0));
    const val = (gi, ci) => this.hmMode === "share"
      ? (totals[gi] ? (100 * h.values[gi][ci]) / totals[gi] : 0) : h.values[gi][ci];
    const all = h.values.flatMap((row, gi) => row.map((_, ci) => val(gi, ci)));
    const max = Math.max(1, ...all);

    if (this.hmView === "bars") {
      box.innerHTML = `${Charts.legend(h.ageGroups.map((g) => [UI.age(g), Charts.ageColor(g)]))}<div class="chart-box lg"><canvas id="hmBars"></canvas></div>`;
      Charts.make(UI.$("#hmBars"), {
        type: "bar",
        data: {
          labels: h.categories,
          datasets: h.ageGroups.map((g, gi) => ({
            label: UI.age(g), data: h.categories.map((_, ci) => +val(gi, ci).toFixed(1)),
            backgroundColor: Charts.ageColor(g), maxBarThickness: 12, borderColor: "#fff", borderWidth: { left: 1, right: 1 },
          })),
        },
        options: {
          scales: { x: Charts.axisNoGrid, y: { ...Charts.axisY, ticks: { color: "#8a93a3", callback: (v) => this.hmMode === "share" ? v + "%" : v } } },
          plugins: { tooltip: { callbacks: { label: (c) => ` ${c.dataset.label}: ${this.hmMode === "share" ? c.raw + "%" : UI.num(c.raw)}` } } },
        },
      });
      return;
    }

    const cols = `110px repeat(${h.categories.length}, minmax(64px, 1fr)) 56px`;
    let html = `<div class="table-wrap"><div class="heatmap" style="grid-template-columns:${cols};min-width:760px">`;
    html += `<div></div>${h.categories.map((c) => `<div class="hm-h">${UI.esc(c)}</div>`).join("")}<div class="hm-h">Total</div>`;
    h.ageGroups.forEach((g, gi) => {
      html += `<div class="hm-r"><span class="ag-swatch me-2" style="background:${Charts.ageColor(g)}"></span>${UI.age(g)}</div>`;
      h.categories.forEach((c, ci) => {
        const v = val(gi, ci);
        const t = v / max;
        const dark = t > 0.5;
        const label = this.hmMode === "share" ? `${v.toFixed(0)}%` : UI.num(v);
        html += `<div class="hm-c" data-g="${UI.esc(g)}" data-c="${UI.esc(c)}" style="background:${Charts.ramp(t)};color:${dark ? "#fff" : "#1b2a44"}"
                  title="${UI.esc(UI.age(g))} · ${UI.esc(c)}: ${UI.num(h.values[gi][ci])} borrowings (${totals[gi] ? ((100 * h.values[gi][ci]) / totals[gi]).toFixed(1) : 0}% of group)">${v ? label : "·"}</div>`;
      });
      html += `<div class="hm-t">${UI.num(totals[gi])}</div>`;
    });
    html += `</div></div>
      <div class="d-flex justify-content-between align-items-center mt-3">
        <div class="hm-scale">Fewer <span class="ramp"></span> More ${this.hmMode === "share" ? "(share within age group)" : "(borrowings)"}</div>
        <span class="hint">Darker = more borrowings</span></div>`;
    box.innerHTML = html;
    UI.$$(".hm-c", box).forEach((cell) => cell.onclick = () => {
      UI.$$(".hm-c.sel", box).forEach((x) => x.classList.remove("sel"));
      cell.classList.add("sel");
      this.cellDetail(cell.dataset.g, cell.dataset.c);
    });
  },

  async cellDetail(group, category) {
    const panel = UI.$("#secCDetail");
    const cats = await UI.categories();
    const cat = cats.find((c) => c.CategoryName === category);
    panel.innerHTML = `<div class="p-3">${UI.skeleton(200)}</div>`;
    const rows = await API.get("/api/analytics/top-books", { ...this.params(), category: cat ? cat.CategoryID : "", ageGroup: group, limit: 6 });
    const total = rows.reduce((a, r) => a + r.Borrowings, 0);
    panel.innerHTML = `<div class="p-3">
      <div class="small-caps">Cell details</div>
      <div class="fw-bold fs-6 mt-1">${UI.age(group)} × ${UI.esc(category)}</div>
      <div class="hint mb-3">Top books in this cell</div>
      ${rows.length ? `<ol class="ps-3 mb-0" style="columns:2;column-gap:32px">${rows.map((r) => `<li class="mb-2" style="break-inside:avoid"><div class="cell-main">${UI.esc(r.Title)}</div>
        <div class="cell-sub">${UI.esc(r.Author)} · <b>${UI.num(r.Borrowings)}</b> borrowings · ${UI.num(r.UniqueReaders)} readers</div></li>`).join("")}</ol>`
        : `<div class="text-secondary small">No borrowings for this combination.</div>`}
      ${total ? `<div class="hint mt-2">Shown books account for ${UI.num(total)} borrowings.</div>` : ""}</div>`;
  },

  /* ---------------- D ---------------- */
  async loadBooks() {
    const rows = await API.get("/api/analytics/top-books", { ...this.params(), ageGroup: this.bookAge, limit: 10 });
    const max = Math.max(1, ...rows.map((r) => r.Borrowings));
    UI.$("#secD").innerHTML = rows.length ? `<div class="table-wrap"><table class="table-x">
      <thead><tr><th>#</th><th>Book title</th><th>Author</th><th>Category</th><th class="r">Borrowings</th><th class="r">Unique readers</th></tr></thead>
      <tbody>${rows.map((r, i) => `<tr>
        <td class="text-secondary num">${i + 1}</td>
        <td class="cell-main">${UI.esc(r.Title)}</td>
        <td class="text-secondary">${UI.esc(r.Author)}</td>
        <td><span class="chip"><span class="sw" style="background:${Charts.catColor(r.CategoryName)}"></span>${UI.esc(r.CategoryName)}</span></td>
        <td class="r num"><div class="d-flex align-items-center gap-2 justify-content-end"><div class="share-bar" style="width:90px"><span style="width:${(100 * r.Borrowings) / max}%"></span></div><b>${UI.num(r.Borrowings)}</b></div></td>
        <td class="r num">${UI.num(r.UniqueReaders)}</td></tr>`).join("")}</tbody></table></div>` : UI.empty();
  },

  drawTopByAge(rows) {
    UI.$("#secD2").innerHTML = UI.AGE_GROUPS.map((g) => {
      const list = rows.filter((r) => r.AgeGroup === g);
      return `<div class="agecard">
        <div class="ag-top"><span class="ag-swatch" style="background:${Charts.ageColor(g)}"></span><span class="ag-name">${UI.age(g)}</span></div>
        ${list.length ? `<ul class="ag-list">${list.map((r) => `<li><span class="text-truncate pe-2" title="${UI.esc(r.Title)}">${r.RankInGroup}. ${UI.esc(r.Title)}</span><b class="num">${UI.num(r.Borrowings)}</b></li>`).join("")}</ul>`
          : `<div class="hint mt-2">No borrowings</div>`}</div>`;
    }).join("");
  },

  /* ---------------- E ---------------- */
  drawDemographics(d) {
    Charts.make(UI.$("#eAge"), {
      type: "bar",
      data: {
        labels: d.byAgeGroup.map((r) => UI.age(r.AgeGroup)),
        datasets: [{ data: d.byAgeGroup.map((r) => r.Members), backgroundColor: d.byAgeGroup.map((r) => Charts.ageColor(r.AgeGroup)), maxBarThickness: 36 }],
      },
      options: {
        scales: { x: Charts.axisNoGrid, y: Charts.axisY },
        plugins: { tooltip: { callbacks: { label: (c) => ` ${c.raw} members`, afterLabel: (c) => ` ${d.byAgeGroup[c.dataIndex].Active} active` } } },
      },
    });

    const total = d.status.reduce((a, s) => a + s.Members, 0) || 1;
    const by = Object.fromEntries(d.status.map((s) => [s.MemberStatus, s.Members]));
    const active = by.Active || 0;
    const inactive = total - active;
    const eng = d.engagement || {};
    UI.$("#eStatus").innerHTML = `
      <div class="agecard"><div class="small-caps">Active vs inactive</div>
        <div class="d-flex align-items-baseline gap-2 mt-1"><span class="fs-4 fw-bold num">${UI.num(active)}</span><span class="text-secondary">active</span>
        <span class="ms-auto text-secondary small num">${UI.num(inactive)} not active</span></div>
        <div class="share-bar mt-2"><span style="width:${(100 * active) / total}%;background:var(--good)"></span></div></div>
      <div class="agecard"><div class="small-caps">Borrowed in last 90 days</div>
        <div class="d-flex align-items-baseline gap-2 mt-1"><span class="fs-4 fw-bold num">${UI.num(eng.EngagedReaders)}</span><span class="text-secondary">readers</span>
        <span class="ms-auto text-secondary small num">${UI.pct((100 * (eng.EngagedReaders || 0)) / Math.max(1, eng.TotalMembers))} of members</span></div>
        <div class="share-bar mt-2"><span style="width:${(100 * (eng.EngagedReaders || 0)) / Math.max(1, eng.TotalMembers)}%"></span></div></div>`;

    Charts.make(UI.$("#eNew"), {
      type: "bar",
      data: {
        labels: d.newMembers.map((r) => UI.month(r.month)),
        datasets: [{ data: d.newMembers.map((r) => r.newMembers), backgroundColor: Charts.PALETTE[2], maxBarThickness: 22 }],
      },
      options: { scales: { x: Charts.axisNoGrid, y: Charts.axisY }, plugins: { tooltip: { callbacks: { label: (c) => ` ${c.raw} new members` } } } },
    });
  },

  /* ---------------- F ---------------- */
  drawTrends() {
    const t = this.trends;
    if (!t) return;
    const old = Chart.getChart(UI.$("#fChart"));
    if (old) old.destroy();
    if (!t.months.length) { UI.$("#fLegend").innerHTML = UI.empty(); return; }

    // Categories that own a hue keep it; everything else becomes "Other" (fixed grey).
    const named = t.series.filter((s) => Charts.catColor(s.category) !== Charts.OTHER);
    const rest = t.series.filter((s) => Charts.catColor(s.category) === Charts.OTHER);
    const series = named.map((s) => ({ label: s.category, data: s.values, color: Charts.catColor(s.category) }));
    if (rest.length) {
      series.push({ label: "Other", data: t.months.map((_, i) => rest.reduce((a, s) => a + s.values[i], 0)), color: Charts.OTHER });
    }
    const stacked = this.trendView === "stacked";
    UI.$("#fLegend").innerHTML = Charts.legend(series.map((s) => [s.label + (s.label === "Other" ? ` (${rest.map((r) => r.category).join(", ")})` : ""), s.color]));
    Charts.make(UI.$("#fChart"), {
      type: stacked ? "bar" : "line",
      data: {
        labels: t.months.map((m) => UI.month(m)),
        datasets: series.map((s) => ({
          label: s.label, data: s.data, backgroundColor: s.color, borderColor: stacked ? "#fff" : s.color,
          borderWidth: stacked ? { top: 2 } : 2, maxBarThickness: 34, pointRadius: stacked ? 0 : 2,
          borderRadius: stacked ? 2 : 0,
        })),
      },
      options: {
        scales: { x: { ...Charts.axisNoGrid, stacked }, y: { ...Charts.axisY, stacked } },
        plugins: { tooltip: { itemSort: (a, b) => b.raw - a.raw, callbacks: {
          footer: (items) => `Total: ${UI.num(items.reduce((a, i) => a + i.raw, 0))}` } } },
      },
    });
  },
};
