/* =========================================================================
   ui.js — small shared helpers: formatting, toasts, modals, empty states.
   ========================================================================= */

const UI = {
  AGE_GROUPS: ["Under 13", "13-17", "18-25", "26-35", "36-50", "51+"],

  $(sel, root = document) { return root.querySelector(sel); },
  $$(sel, root = document) { return [...root.querySelectorAll(sel)]; },

  /** Escape text before putting it into HTML (prevents broken layout / XSS). */
  esc(v) {
    return String(v ?? "").replace(/[&<>"']/g, (c) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  },

  num(n, digits = 0) {
    if (n === null || n === undefined || isNaN(n)) return "–";
    return Number(n).toLocaleString("en-IN", { maximumFractionDigits: digits, minimumFractionDigits: digits });
  },
  pct(n, digits = 1) { return n === null || n === undefined ? "–" : `${Number(n).toFixed(digits)}%`; },

  /** "18-25" -> "18–25" for display (SQL uses a plain hyphen). */
  age(g) { return String(g || "").replace(/(\d)-(\d)/, "$1–$2"); },

  date(d) {
    if (!d) return "–";
    const dt = new Date(d + "T00:00:00");
    return dt.toLocaleDateString("en-GB", { day: "2-digit", month: "short", year: "numeric" });
  },
  month(d, long = false) {
    const dt = new Date(d.slice(0, 7) + "-01T00:00:00");
    return dt.toLocaleDateString("en-GB", { month: "short", year: long ? "numeric" : "2-digit" });
  },
  iso(dt) {
    const z = (n) => String(n).padStart(2, "0");
    return `${dt.getFullYear()}-${z(dt.getMonth() + 1)}-${z(dt.getDate())}`;
  },
  monthsAgo(n) {
    const d = new Date();
    d.setDate(1);
    d.setMonth(d.getMonth() - n);
    return this.iso(d);
  },

  lastDayPrevMonth() {
    const d = new Date();
    d.setDate(0);            // day 0 of this month = last day of previous month
    return this.iso(d);
  },

  initials(name) {
    return String(name || "?").split(/\s+/).slice(0, 2).map((p) => p[0]).join("").toUpperCase();
  },
  /** Stable avatar colour from the member ID (identity, not meaning). */
  avatarColor(id) {
    const c = ["#2f6fd6", "#00806a", "#b2582a", "#6a4ce2", "#b8457a", "#2b7a3d", "#8a6d00", "#c4321f"];
    return c[Math.abs(Number(id) || 0) % c.length];
  },
  avatar(id, name, size = 34) {
    return `<span class="avatar" style="background:${this.avatarColor(id)};width:${size}px;height:${size}px">${this.esc(this.initials(name))}</span>`;
  },

  statusChip(s) {
    const map = {
      Active: ["ok", "bi-check-circle-fill"], Returned: ["ok", "bi-check2-circle"],
      Issued: ["warn", "bi-hourglass-split"], Inactive: ["muted", "bi-pause-circle"],
      Suspended: ["bad", "bi-slash-circle"], Overdue: ["bad", "bi-exclamation-triangle-fill"],
    };
    const [cls, icon] = map[s] || ["muted", "bi-dot"];
    return `<span class="status ${cls}"><i class="bi ${icon}"></i>${this.esc(s)}</span>`;
  },

  debounce(fn, ms = 300) {
    let t;
    return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); };
  },

  /* ---------------- toasts ---------------- */
  toast(msg, type = "ok") {
    const el = document.createElement("div");
    el.className = `toast-x ${type === "err" ? "err" : ""}`;
    el.innerHTML = `<i class="bi ${type === "err" ? "bi-x-circle" : "bi-check-circle"}"></i><div>${this.esc(msg)}</div>`;
    this.$("#toasts").appendChild(el);
    setTimeout(() => { el.style.opacity = "0"; el.style.transition = "opacity .3s"; }, 3800);
    setTimeout(() => el.remove(), 4200);
  },

  /* ---------------- loading / empty / error ---------------- */
  skeleton(h = 280) { return `<div class="skeleton" style="height:${h}px"></div>`; },
  empty(text = "No data for these filters.", icon = "bi-inbox") {
    return `<div class="empty"><i class="bi ${icon}"></i>${this.esc(text)}</div>`;
  },
  errorPanel(err) {
    const offline = err && (err.status === 503 || /reach|connect/i.test(err.message));
    return `
      <div class="card-x error-panel">
        <div class="d-flex align-items-center gap-2 mb-2">
          <span class="kpi-icon red"><i class="bi bi-database-x"></i></span>
          <h2 class="m-0">${offline ? "Can't reach SQL Server" : "Something went wrong"}</h2>
        </div>
        <p class="text-secondary">${this.esc(err && err.message)}</p>
        ${offline ? `<ol class="text-secondary small mb-3">
          <li>Make sure the <b>SQL Server (MSSQLSERVER / SQLEXPRESS)</b> service is running (Windows: <code>services.msc</code>).</li>
          <li>Check <code>backend/.env</code> → <code>DB_SERVER</code> matches the server name you use in SSMS.</li>
          <li>Run <code>python init_db.py --check</code> in the backend folder to test the connection.</li>
        </ol>` : ""}
        <button class="btn btn-primary" onclick="App.render()"><i class="bi bi-arrow-clockwise"></i> Try again</button>
      </div>`;
  },

  /* ---------------- generic form modal ----------------
     fields: [{name, label, type, options, required, col, placeholder, help}]
     onSubmit(values) must return a Promise; throw to show an error. */
  form({ title, fields, values = {}, submitLabel = "Save", onSubmit }) {
    const body = this.$("#formModalBody");
    this.$("#formModalTitle").textContent = title;
    this.$("#formModalSubmit").textContent = submitLabel;
    this.$("#formModalError").textContent = "";
    body.innerHTML = `<div class="row g-3">${fields.map((f) => {
      const v = values[f.name] ?? f.value ?? "";
      const req = f.required ? "required" : "";
      let input;
      if (f.type === "select") {
        input = `<select class="form-select" name="${f.name}" ${req}>${f.options.map((o) =>
          `<option value="${this.esc(o.value)}" ${String(o.value) === String(v) ? "selected" : ""}>${this.esc(o.label)}</option>`).join("")}</select>`;
      } else if (f.type === "textarea") {
        input = `<textarea class="form-control" name="${f.name}" rows="3" ${req} placeholder="${this.esc(f.placeholder || "")}">${this.esc(v)}</textarea>`;
      } else {
        input = `<input class="form-control" type="${f.type || "text"}" name="${f.name}" value="${this.esc(v)}" ${req}
                  placeholder="${this.esc(f.placeholder || "")}" ${f.min !== undefined ? `min="${f.min}"` : ""} ${f.max !== undefined ? `max="${f.max}"` : ""}>`;
      }
      return `<div class="col-md-${f.col || 6}">
                <label class="form-label">${this.esc(f.label)}${f.required ? ' <span class="text-danger">*</span>' : ""}</label>
                ${input}${f.help ? `<div class="hint mt-1">${this.esc(f.help)}</div>` : ""}</div>`;
    }).join("")}</div>`;

    const modalEl = this.$("#formModal");
    const modal = bootstrap.Modal.getOrCreateInstance(modalEl);
    const form = this.$("#formModalForm");
    form.onsubmit = async (e) => {
      e.preventDefault();
      const data = Object.fromEntries(new FormData(form).entries());
      const btn = this.$("#formModalSubmit");
      btn.disabled = true;
      try {
        await onSubmit(data);
        modal.hide();
      } catch (err) {
        this.$("#formModalError").textContent = err.message;
      } finally {
        btn.disabled = false;
      }
    };
    modal.show();
    setTimeout(() => { const first = body.querySelector("input,select,textarea"); first && first.focus(); }, 350);
  },

  confirm({ title, text, okLabel = "Delete" }) {
    return new Promise((resolve) => {
      this.$("#confirmTitle").textContent = title;
      this.$("#confirmText").textContent = text;
      const ok = this.$("#confirmOk");
      ok.textContent = okLabel;
      const modalEl = this.$("#confirmModal");
      const modal = bootstrap.Modal.getOrCreateInstance(modalEl);
      let answered = false;
      ok.onclick = () => { answered = true; modal.hide(); resolve(true); };
      modalEl.addEventListener("hidden.bs.modal", () => { if (!answered) resolve(false); }, { once: true });
      modal.show();
    });
  },

  /** Category <option> list, cached after the first call. */
  _cats: null,
  async categories(force = false) {
    if (!this._cats || force) this._cats = await API.get("/api/categories");
    return this._cats;
  },
  async categoryOptions(allLabel = "All categories") {
    const cats = await this.categories();
    return `<option value="">${allLabel}</option>` +
      cats.map((c) => `<option value="${c.CategoryID}">${this.esc(c.CategoryName)}</option>`).join("");
  },
};
