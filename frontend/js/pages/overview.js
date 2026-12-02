/* =========================================================================
   Overview — KPI cards, answers to the key questions, headline charts.
   Every number comes from SQL Server through /api/... endpoints.
   ========================================================================= */
window.Pages = window.Pages || {};

Pages.overview = {
  title: "Overview",

  async render(root) {
    root.innerHTML = `
      <div class="page-head">
        <div><h1>Reading intelligence overview</h1>
        <p>How members of every age use the library — calculated live from SQL Server borrowing records.</p></div>
        <div class="actions"><a class="btn btn-light-x" href="#/analytics"><i class="bi bi-bar-chart-line"></i> Full analytics</a></div>
      </div>
      <div class="grid g-kpi mb-20" id="kpis">${Array(6).fill(`<div class="card-x">${UI.skeleton(132)}</div>`).join("")}</div>
      <div class="grid g-4 mb-20" id="insights">${Array(4).fill(`<div class="card-x">${UI.skeleton(132)}</div>`).join("")}</div>
      <div class="grid g-8-4 mb-20">
        <div class="card-x"><div class="card-h"><div><h3>Borrowings per month</h3><div class="sub">Last 12 complete months · all categories</div></div></div>
          <div class="card-b"><div class="chart-box"><canvas id="ovMonthly"></canvas></div></div></div>
        <div class="card-x"><div class="card-h"><div><h3>Most popular categories</h3><div class="sub">Share of all borrowings</div></div></div>
          <div class="card-b"><div class="chart-box"><canvas id="ovCats"></canvas></div></div></div>
      </div>
      <div class="grid g-5-7 mb-20">
        <div class="card-x"><div class="card-h"><div><h3>Borrowings by age group</h3><div class="sub">Age at the time of borrowing</div></div></div>
          <div class="card-b"><div class="chart-box"><canvas id="ovAge"></canvas></div></div></div>
        <div class="card-x"><div class="card-h"><div><h3>Most borrowed books</h3><div class="sub">All time</div></div>
          <div class="tools"><a class="btn btn-ghost btn-sm" href="#/analytics">View all <i class="bi bi-arrow-right"></i></a></div></div>
          <div class="card-b flush" id="ovBooks">${UI.skeleton(240)}</div></div>
      </div>
      <div class="card-x"><div class="card-h"><div><h3>Most active readers</h3><div class="sub">Members with the most borrowings · names only, no contact details</div></div></div>
        <div class="card-b flush" id="ovReaders">${UI.skeleton(200)}</div></div>`;

    const [summary, insights, monthly, cats, ages, books, readers] = await Promise.all([
      API.get("/api/dashboard/summary"),
      API.get("/api/analytics/insights"),
      API.get("/api/analytics/monthly-trends", { from: UI.monthsAgo(12), to: UI.lastDayPrevMonth() }),
      API.get("/api/analytics/categories"),
      API.get("/api/analytics/age-groups"),
      API.get("/api/analytics/top-books", { limit: 6 }),
      API.get("/api/analytics/frequent-borrowers", { limit: 6 }),
    ]);

    this.kpis(summary);
    this.insights(insights);
    this.monthly(monthly);
    this.categories(cats);
    this.ageGroups(ages);
    this.books(books);
    this.readers(readers);
  },

  kpis(s) {
    const change = s.BorrowingsPrev30 ? ((s.BorrowingsLast30 - s.BorrowingsPrev30) / s.BorrowingsPrev30) * 100 : null;
    const trend = change === null ? "" :
      `<span class="${change >= 0 ? "trend-up" : "trend-down"}"><i class="bi ${change >= 0 ? "bi-arrow-up-right" : "bi-arrow-down-right"}"></i>${Math.abs(change).toFixed(0)}%</span> last 30 days`;
    const cards = [
      ["bi-people", "", "Registered members", s.TotalMembers, `+${UI.num(s.NewMembersLast30)} joined in 30 days`],
      ["bi-journal-bookmark", "violet", "Book titles", s.TotalTitles, `${UI.num(s.TotalCopies)} physical copies`],
      ["bi-arrow-left-right", "teal", "Total borrowings", s.TotalBorrowings, trend || "All time"],
      ["bi-box-arrow-up-right", "amber", "Currently issued", s.CurrentlyIssued, `${UI.pct((100 * s.CurrentlyIssued) / Math.max(1, s.TotalCopies))} of copies out`],
      ["bi-person-check", "green", "Active members", s.ActiveMembers, `${UI.num(s.ReadersLast90)} borrowed in 90 days`],
      ["bi-exclamation-triangle", "red", "Overdue books", s.OverdueBooks, s.OverdueBooks ? `<a href="#/circulation">Review overdue loans →</a>` : "Nothing overdue"],
    ];
    UI.$("#kpis").innerHTML = cards.map(([icon, tone, label, value, foot]) => `
      <div class="card-x kpi">
        <div class="kpi-icon ${tone}"><i class="bi ${icon}"></i></div>
        <div class="kpi-label">${label}</div>
        <div class="kpi-value">${UI.num(value)}</div>
        <div class="kpi-foot">${foot}</div>
      </div>`).join("");
  },

  insights(i) {
    const y = i.youngEducationVsTechnology || { education: 0, technology: 0 };
    const ratio = y.technology ? (y.education / y.technology) : null;
    const youngAnswer = y.education >= y.technology ? "Education" : "Technology";
    const fav = i.favourite18to25;
    const cards = [
      ["Which age group borrows the most?",
        i.topAgeGroup ? UI.age(i.topAgeGroup.ageGroup) : "–",
        i.topAgeGroup ? `${UI.num(i.topAgeGroup.borrowings)} borrowings, the highest of all groups` : ""],
      ["Most popular among readers aged 18–25",
        fav ? UI.esc(fav.category) : "–",
        fav ? `${UI.num(fav.borrowings)} borrowings by 18–25 year-olds` : "No borrowings yet"],
      ["Under-18s: education or technology?",
        youngAnswer,
        `Education ${UI.num(y.education)} vs Technology ${UI.num(y.technology)}${ratio ? ` · ${ratio >= 1 ? ratio.toFixed(1) + "×" : (1 / ratio).toFixed(1) + "× the other way"}` : ""}`],
      ["What adults (26+) read most",
        `<div class="chip-row">${(i.adultTopCategories || []).map((c) =>
          `<span class="chip"><span class="sw" style="background:${Charts.catColor(c.category)}"></span>${UI.esc(c.category)}</span>`).join("")}</div>`,
        `${UI.num(i.heavyReaders)} members have borrowed more than 5 books`],
    ];
    UI.$("#insights").innerHTML = cards.map(([q, a, d]) => `
      <div class="card-x insight"><div class="q">${q}</div><div class="a">${a}</div><div class="d">${d}</div></div>`).join("");
  },

  monthly(t) {
    const ctx = UI.$("#ovMonthly");
    const grad = ctx.getContext("2d").createLinearGradient(0, 0, 0, 280);
    grad.addColorStop(0, "rgba(37,125,224,.22)");
    grad.addColorStop(1, "rgba(37,125,224,0)");
    Charts.make(ctx, {
      type: "line",
      data: {
        labels: t.months.map((m) => UI.month(m)),
        datasets: [{ label: "Borrowings", data: t.totals, borderColor: Charts.PALETTE[0], backgroundColor: grad, fill: true, pointRadius: 3, pointBackgroundColor: "#fff", pointBorderWidth: 2 }],
      },
      options: { scales: { x: Charts.axisNoGrid, y: Charts.axisY } },
    });
  },

  categories(rows) {
    const top = rows.filter((r) => r.Borrowings > 0).slice(0, 8);
    Charts.make(UI.$("#ovCats"), {
      type: "bar",
      data: {
        labels: top.map((r) => r.CategoryName),
        datasets: [{ data: top.map((r) => r.SharePct), backgroundColor: Charts.PALETTE[0], maxBarThickness: 16 }],
      },
      options: {
        indexAxis: "y",
        scales: { x: { ...Charts.axisY, ticks: { callback: (v) => v + "%", color: "#8a93a3" } }, y: Charts.axisNoGrid },
        plugins: { tooltip: { callbacks: { label: (c) => ` ${c.raw}% · ${UI.num(top[c.dataIndex].Borrowings)} borrowings` } } },
        interaction: { mode: "nearest", intersect: true },
      },
    });
  },

  ageGroups(rows) {
    Charts.make(UI.$("#ovAge"), {
      type: "bar",
      data: {
        labels: rows.map((r) => UI.age(r.ageGroup)),
        datasets: [{ data: rows.map((r) => r.borrowings), backgroundColor: rows.map((r) => Charts.ageColor(r.ageGroup)), maxBarThickness: 44 }],
      },
      options: {
        scales: { x: Charts.axisNoGrid, y: Charts.axisY },
        plugins: { tooltip: { callbacks: {
          label: (c) => ` ${UI.num(c.raw)} borrowings`,
          afterLabel: (c) => ` ${UI.num(rows[c.dataIndex].uniqueReaders)} readers · ${rows[c.dataIndex].perReader} per reader`,
        } } },
      },
    });
  },

  books(rows) {
    const max = Math.max(1, ...rows.map((r) => r.Borrowings));
    UI.$("#ovBooks").innerHTML = `<div class="table-wrap"><table class="table-x">
      <thead><tr><th>#</th><th>Book</th><th>Category</th><th class="r">Borrowings</th><th class="r">Readers</th></tr></thead>
      <tbody>${rows.map((r, i) => `<tr>
        <td class="text-secondary num">${i + 1}</td>
        <td><div class="cell-main">${UI.esc(r.Title)}</div><div class="cell-sub">${UI.esc(r.Author)}</div></td>
        <td><span class="chip"><span class="sw" style="background:${Charts.catColor(r.CategoryName)}"></span>${UI.esc(r.CategoryName)}</span></td>
        <td class="r num"><div class="d-flex align-items-center gap-2 justify-content-end"><div class="share-bar" style="width:80px"><span style="width:${(100 * r.Borrowings) / max}%"></span></div><b>${UI.num(r.Borrowings)}</b></div></td>
        <td class="r num">${UI.num(r.UniqueReaders)}</td></tr>`).join("")}</tbody></table></div>`;
  },

  readers(rows) {
    UI.$("#ovReaders").innerHTML = rows.length ? `<div class="table-wrap"><table class="table-x">
      <thead><tr><th>Member</th><th class="r">Borrowings</th><th class="r">Categories explored</th><th>Last borrowed</th><th></th></tr></thead>
      <tbody>${rows.map((r) => `<tr class="clickable" onclick="Pages.members.openProfile(${r.MemberID})">
        <td><div class="who">${UI.avatar(r.MemberID, r.MemberName)}<div class="cell-main">${UI.esc(r.MemberName)}</div></div></td>
        <td class="r num"><b>${UI.num(r.Borrowings)}</b></td>
        <td class="r num">${UI.num(r.Categories)}</td>
        <td>${UI.date(r.LastBorrowed)}</td>
        <td class="r"><i class="bi bi-chevron-right text-secondary"></i></td></tr>`).join("")}</tbody></table></div>` : UI.empty();
  },
};
