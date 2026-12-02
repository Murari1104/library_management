/* =========================================================================
   SQL Explorer — the real T-SQL behind the dashboard.
   For each query: code, what it does, why it is used, and the LIVE result
   from SQL Server. Plus a read-only console for your own SELECT queries.
   ========================================================================= */
window.Pages = window.Pages || {};

Pages.sql = {
  title: "SQL Explorer",
  current: null,

  KEYWORDS: new Set(("SELECT FROM WHERE AND OR NOT IN IS NULL AS ON JOIN INNER LEFT RIGHT OUTER FULL CROSS APPLY GROUP BY ORDER HAVING " +
    "TOP WITH TIES DISTINCT CASE WHEN THEN ELSE END ASC DESC OVER PARTITION EXISTS BETWEEN LIKE UNION ALL EXEC CREATE VIEW " +
    "PROCEDURE FUNCTION RETURNS RETURN TABLE BEGIN DECLARE SET INSERT INTO VALUES UPDATE DELETE IF THROW TRANSACTION COMMIT " +
    "ROLLBACK OUTPUT NOCOUNT XACT_ABORT ON OFF OFFSET ROWS FETCH NEXT ONLY USE GO DATE INT DECIMAL VARCHAR NVARCHAR").split(" ")),
  FUNCS: new Set(("COUNT SUM AVG MIN MAX CAST DATEDIFF DATEADD GETDATE DATEFROMPARTS YEAR MONTH FORMAT ROW_NUMBER RANK DENSE_RANK " +
    "LAG LEAD ISNULL NULLIF COALESCE SCOPE_IDENTITY OBJECT_DEFINITION OBJECT_ID").split(" ")),

  /** Tiny T-SQL highlighter: comments, strings, numbers, keywords, functions. */
  highlight(sql) {
    const re = /(--[^\n]*|\/\*[\s\S]*?\*\/)|(N?'(?:[^']|'')*')|(\b\d+(?:\.\d+)?\b)|([A-Za-z_@#][\w@#$]*)|([\s\S])/g;
    let out = "", m;
    while ((m = re.exec(sql))) {
      const [tok, cm, str, num, word] = m;
      if (cm) out += `<span class="cm">${UI.esc(cm)}</span>`;
      else if (str) out += `<span class="str">${UI.esc(str)}</span>`;
      else if (num) out += `<span class="num">${num}</span>`;
      else if (word) {
        const u = word.toUpperCase();
        if (this.FUNCS.has(u)) out += `<span class="fn">${UI.esc(word)}</span>`;
        else if (this.KEYWORDS.has(u)) out += `<span class="kw">${UI.esc(word)}</span>`;
        else out += UI.esc(word);
      } else out += UI.esc(tok);
    }
    return out;
  },

  async render(root, params = {}) {
    root.innerHTML = `
      <div class="page-head">
        <div><h1>SQL Explorer</h1><p>The actual Microsoft SQL Server queries behind the dashboard — run live against <b>LibraryManagement</b>.</p></div>
        <div class="actions"><a class="btn btn-light-x" href="#/sql?q=console" id="toConsole"><i class="bi bi-terminal"></i> Query console</a></div>
      </div>
      <div class="sql-layout">
        <div class="card-x sql-list" id="sqlList">${UI.skeleton(500)}</div>
        <div id="sqlMain">${UI.skeleton(500)}</div>
      </div>`;
    this.catalogue = await API.get("/api/sql/queries");
    this.drawList();
    const first = params.q || (this.current && this.current) || this.catalogue[0].id;
    this.open(first);
  },

  drawList() {
    let group = null, n = 0, html = "";
    this.catalogue.forEach((q) => {
      if (q.group !== group) { group = q.group; html += `<div class="grp">${UI.esc(group)}</div>`; n = 0; }
      n++;
      const badge = q.group === "Business questions" ? q.concept : n;
      html += `<div class="sql-item" data-id="${q.id}"><span class="n">${UI.esc(badge)}</span>
        <div><div class="t">${UI.esc(q.group === "Business questions" ? q.title : q.concept)}</div>
        <div class="c">${UI.esc(q.group === "Business questions" ? "Question " + q.concept : q.title)}</div></div></div>`;
    });
    html += `<div class="grp">Try it yourself</div><div class="sql-item" data-id="console"><span class="n"><i class="bi bi-terminal"></i></span>
      <div><div class="t">Read-only query console</div><div class="c">Write your own SELECT</div></div></div>`;
    UI.$("#sqlList").innerHTML = html;
    UI.$$(".sql-item").forEach((el) => el.onclick = () => {
      history.replaceState(null, "", `#/sql?q=${el.dataset.id}`);
      this.open(el.dataset.id);
    });
  },

  async open(id) {
    this.current = id;
    UI.$$(".sql-item").forEach((el) => el.classList.toggle("active", el.dataset.id === id));
    if (id === "console") return this.console();
    const q = this.catalogue.find((x) => x.id === id) || this.catalogue[0];
    const main = UI.$("#sqlMain");
    main.innerHTML = `
      <div class="card-x mb-20">
        <div class="card-h"><div>
          <div class="d-flex gap-2 align-items-center mb-1"><span class="chip blue">${UI.esc(q.group === "Business questions" ? "Question " + q.concept : q.concept)}</span></div>
          <h3 style="font-size:18px">${UI.esc(q.title)}</h3></div></div>
        <div class="card-b">
          <div class="explain mb-3">
            <div><h6><i class="bi bi-gear me-1"></i>What the query does</h6><p>${UI.esc(q.what)}</p></div>
            <div><h6><i class="bi bi-lightbulb me-1"></i>Why it is used</h6><p>${UI.esc(q.why)}</p></div>
          </div>
          <div class="code-wrap">
            <button class="btn btn-sm copy-btn" id="copySql"><i class="bi bi-clipboard"></i> Copy query</button>
            <pre class="code">${this.highlight(q.sql)}</pre>
          </div>
          <div class="d-flex align-items-center gap-2 mt-3">
            <button class="btn btn-primary btn-sm" id="runSql"><i class="bi bi-play-fill"></i> Run on SQL Server</button>
            <span class="hint" id="runMeta"></span>
          </div>
          <div id="defBox"></div>
        </div>
      </div>
      <div class="card-x"><div class="card-h"><div><h3>Actual result from SQL Server</h3><div class="sub" id="resSub">Running…</div></div></div>
        <div class="card-b flush"><div class="table-wrap" style="max-height:520px" id="resBox">${UI.skeleton(200)}</div></div></div>`;

    UI.$("#copySql").onclick = () => this.copy(q.sql, UI.$("#copySql"));
    UI.$("#runSql").onclick = () => this.run(q);
    this.run(q);
  },

  async copy(text, btn) {
    try {
      await navigator.clipboard.writeText(text);
    } catch (_) {   // fallback for older browsers
      const ta = document.createElement("textarea"); ta.value = text; document.body.appendChild(ta); ta.select();
      document.execCommand("copy"); ta.remove();
    }
    const old = btn.innerHTML;
    btn.innerHTML = `<i class="bi bi-check2"></i> Copied`;
    setTimeout(() => (btn.innerHTML = old), 1500);
  },

  async run(q) {
    const t0 = performance.now();
    UI.$("#resSub").textContent = "Running…";
    try {
      const r = await API.get(`/api/sql/queries/${q.id}/run`);
      const ms = Math.round(performance.now() - t0);
      UI.$("#runMeta").textContent = `Executed at ${new Date().toLocaleTimeString()} · ${ms} ms round trip`;
      UI.$("#resSub").textContent = `${r.rows.length} row${r.rows.length === 1 ? "" : "s"}${r.truncated ? " (first 500 shown)" : ""} · ${r.columns.length} columns`;
      UI.$("#resBox").innerHTML = this.table(r);
      if (r.definition) {
        UI.$("#defBox").innerHTML = `<details class="mt-3"><summary class="fw-semibold" style="cursor:pointer">
          Definition stored in SQL Server — <code>${UI.esc(q.definition_of)}</code></summary>
          <div class="code-wrap mt-2"><button class="btn btn-sm copy-btn" id="copyDef"><i class="bi bi-clipboard"></i> Copy</button>
          <pre class="code">${this.highlight(r.definition.trim())}</pre></div></details>`;
        UI.$("#copyDef").onclick = () => this.copy(r.definition, UI.$("#copyDef"));
      }
    } catch (err) {
      UI.$("#resSub").textContent = "Error";
      UI.$("#resBox").innerHTML = `<div class="p-4 text-danger"><i class="bi bi-x-octagon me-2"></i>${UI.esc(err.message)}</div>`;
    }
  },

  table(r) {
    if (!r.columns.length) return UI.empty("The statement ran but returned no result set.");
    if (!r.rows.length) return `<table class="table-x"><thead><tr>${r.columns.map((c) => `<th>${UI.esc(c)}</th>`).join("")}</tr></thead></table>${UI.empty("0 rows returned.")}`;
    const numeric = r.columns.map((_, i) => r.rows.every((row) => row[i] === null || typeof row[i] === "number"));
    return `<table class="table-x"><thead><tr>${r.columns.map((c, i) => `<th class="${numeric[i] ? "r" : ""}">${UI.esc(c)}</th>`).join("")}</tr></thead>
      <tbody>${r.rows.map((row) => `<tr>${row.map((v, i) => `<td class="${numeric[i] ? "r num" : ""}">${v === null ? '<span class="hint">NULL</span>' : UI.esc(v)}</td>`).join("")}</tr>`).join("")}</tbody></table>`;
  },

  console() {
    const examples = [
      ["Borrowings by weekday", "SELECT DATENAME(WEEKDAY, IssueDate) AS Weekday,\n       COUNT(*) AS Borrowings\nFROM dbo.BookTransactions\nGROUP BY DATENAME(WEEKDAY, IssueDate), DATEPART(WEEKDAY, IssueDate)\nORDER BY DATEPART(WEEKDAY, IssueDate);"],
      ["Overdue loans right now", "SELECT TransactionID, Title, MemberName, DueDate, DaysOverdue\nFROM dbo.vw_BorrowingDetails\nWHERE EffectiveStatus = 'Overdue'\nORDER BY DaysOverdue DESC;"],
      ["Fiction readers by age group", "SELECT AgeGroup, COUNT(DISTINCT MemberID) AS FictionReaders\nFROM dbo.vw_BorrowingDetails\nWHERE CategoryName = 'Fiction'\nGROUP BY AgeGroup, AgeGroupOrder\nORDER BY AgeGroupOrder;"],
      ["List all tables & views", "SELECT TABLE_NAME, TABLE_TYPE\nFROM INFORMATION_SCHEMA.TABLES\nORDER BY TABLE_TYPE, TABLE_NAME;"],
    ];
    UI.$("#sqlMain").innerHTML = `
      <div class="card-x mb-20">
        <div class="card-h"><div><h3 style="font-size:18px">Read-only query console</h3>
          <div class="sub">Write any SELECT / WITH query. It runs inside a transaction that is always rolled back, max 500 rows, 15 s timeout.</div></div></div>
        <div class="card-b">
          <div class="d-flex flex-wrap gap-2 mb-2">${examples.map(([l], i) => `<button class="btn btn-light-x btn-sm" data-ex="${i}">${UI.esc(l)}</button>`).join("")}</div>
          <textarea class="form-control sql-console" id="consoleSql" spellcheck="false">${UI.esc(examples[0][1])}</textarea>
          <div class="d-flex align-items-center gap-2 mt-3">
            <button class="btn btn-primary btn-sm" id="consoleRun"><i class="bi bi-play-fill"></i> Run query</button>
            <span class="hint">Ctrl + Enter to run</span>
            <span class="hint ms-auto" id="consoleMeta"></span>
          </div>
        </div>
      </div>
      <div class="card-x"><div class="card-h"><div><h3>Result</h3><div class="sub" id="consoleSub">Run a query to see results.</div></div></div>
        <div class="card-b flush"><div class="table-wrap" style="max-height:520px" id="consoleBox"></div></div></div>`;
    UI.$$("[data-ex]").forEach((b) => b.onclick = () => { UI.$("#consoleSql").value = examples[b.dataset.ex][1]; this.runConsole(); });
    UI.$("#consoleRun").onclick = () => this.runConsole();
    UI.$("#consoleSql").onkeydown = (e) => { if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) { e.preventDefault(); this.runConsole(); } };
    this.runConsole();
  },

  async runConsole() {
    const sql = UI.$("#consoleSql").value;
    const t0 = performance.now();
    UI.$("#consoleSub").textContent = "Running…";
    try {
      const r = await API.post("/api/sql/console", { sql });
      UI.$("#consoleMeta").textContent = `${Math.round(performance.now() - t0)} ms`;
      UI.$("#consoleSub").textContent = `${r.rows.length} row${r.rows.length === 1 ? "" : "s"}${r.truncated ? " (first 500 shown)" : ""}`;
      UI.$("#consoleBox").innerHTML = this.table(r);
    } catch (err) {
      UI.$("#consoleSub").textContent = "Error";
      UI.$("#consoleBox").innerHTML = `<div class="p-4 text-danger"><i class="bi bi-x-octagon me-2"></i>${UI.esc(err.message)}</div>`;
    }
  },
};
