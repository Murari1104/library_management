/* =========================================================================
   app.js — starts the dashboard: hash router, sidebar, connection status.
   URL format:  #/page?param=value   e.g. #/circulation?member=12
   ========================================================================= */

const App = {
  route: null,
  routes: ["overview", "analytics", "members", "books", "categories", "circulation", "transactions", "sql"],

  parseHash() {
    const raw = (location.hash || "#/overview").slice(2);
    const [name, query] = raw.split("?");
    const params = Object.fromEntries(new URLSearchParams(query || ""));
    return { name: this.routes.includes(name) ? name : "overview", params };
  },

  async render() {
    const { name, params } = this.parseHash();
    const page = Pages[name];
    this.route = name;
    Charts.destroyAll();
    document.title = `${page.title} · Librora`;
    UI.$("#crumbTitle").textContent = page.title;
    UI.$$(".nav-link-l").forEach((a) => a.classList.toggle("active", a.dataset.route === name));
    UI.$("#sidebar").classList.remove("open");
    // close any drawer / dialog left open from the previous page
    const drawer = bootstrap.Offcanvas.getInstance("#profileDrawer");
    if (drawer) drawer.hide();
    ["#formModal", "#confirmModal"].forEach((id) => { const m = bootstrap.Modal.getInstance(id); if (m) m.hide(); });

    const view = UI.$("#view");
    view.innerHTML = `<div class="view"></div>`;
    const root = view.firstElementChild;
    try {
      await page.render(root, params);
    } catch (err) {
      console.error(err);
      root.innerHTML = UI.errorPanel(err);
    }
    window.scrollTo({ top: 0 });
  },

  async checkConnection() {
    try {
      const h = await API.get("/api/health");
      UI.$("#connDot").className = "dot ok";
      UI.$("#connTitle").textContent = "SQL Server connected";
      UI.$("#connMeta").textContent = `${h.database.ServerName} · ${h.database.DatabaseName}`;
      UI.$("#connCard").title = `SQL Server ${h.database.Version} (${h.database.Edition})\nDriver: ${h.database.Driver}\nAuth: ${h.database.Auth}`;
      return true;
    } catch (err) {
      UI.$("#connDot").className = "dot err";
      UI.$("#connTitle").textContent = "Not connected";
      UI.$("#connMeta").textContent = err.message.slice(0, 90);
      return false;
    }
  },

  async refreshBadges() {
    try {
      const s = await API.get("/api/dashboard/summary");
      const b = UI.$("#overdueBadge");
      b.textContent = s.OverdueBooks;
      b.classList.toggle("d-none", !s.OverdueBooks);
    } catch (_) { /* ignore */ }
  },

  async start() {
    Charts.setup();
    UI.$("#todayLabel").textContent = new Date().toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "long", year: "numeric" });
    UI.$("#menuToggle").onclick = () => UI.$("#sidebar").classList.toggle("open");
    UI.$("#refreshBtn").onclick = async () => { UI._cats = null; await Charts.initCategoryColors(); this.render(); this.refreshBadges(); };
    window.addEventListener("scroll", () => UI.$("#topbar").classList.toggle("scrolled", window.scrollY > 4));
    window.addEventListener("hashchange", () => this.render());

    const ok = await this.checkConnection();
    if (ok) {
      await Charts.initCategoryColors();
      this.refreshBadges();
    }
    this.render();
    setInterval(() => this.checkConnection(), 30000);
  },
};

document.addEventListener("DOMContentLoaded", () => App.start());
