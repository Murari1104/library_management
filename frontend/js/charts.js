/* =========================================================================
   charts.js — Chart.js defaults and the colour system.

   Colour rules used across the app:
   * Categorical palette (8 validated hues) in a FIXED order.
   * Age groups always use the same colour everywhere (slot 1..6).
   * Categories get a colour from their overall popularity rank, computed
     ONCE at start-up, so filtering never repaints a category.
     Only the top 7 categories get a hue; the rest fold into grey "Other".
   * Magnitude (heatmap) uses a single blue ramp, light -> dark.
   ========================================================================= */

const Charts = {
  PALETTE: ["#257de0", "#f47230", "#00b894", "#f2a600", "#ee7fac", "#008a17", "#6a4ce2", "#ec4647"],
  OTHER: "#a3acba",
  BLUE_RAMP: ["#eef5fe", "#cce3fd", "#9dc8f7", "#6aabf1", "#338ced", "#2370cd", "#1757ac", "#0e3d7e"],

  ageColor(group) {
    const i = UI.AGE_GROUPS.indexOf(group);
    return i >= 0 ? this.PALETTE[i] : this.OTHER;
  },

  categoryColors: {},          // name -> colour, filled by initCategoryColors()
  async initCategoryColors() {
    try {
      const rows = await API.get("/api/analytics/categories");
      rows.forEach((r, i) => { this.categoryColors[r.CategoryName] = i < 7 ? this.PALETTE[i] : this.OTHER; });
    } catch (_) { /* colours fall back to grey */ }
  },
  catColor(name) { return this.categoryColors[name] || this.OTHER; },

  /** Interpolate on the blue ramp: t in [0,1]. */
  ramp(t) {
    const r = this.BLUE_RAMP;
    const x = Math.max(0, Math.min(1, t)) * (r.length - 1);
    const i = Math.floor(x), f = x - i;
    if (i >= r.length - 1) return r[r.length - 1];
    const a = this.hex(r[i]), b = this.hex(r[i + 1]);
    const m = a.map((v, k) => Math.round(v + (b[k] - v) * f));
    return `rgb(${m[0]},${m[1]},${m[2]})`;
  },
  hex(h) { return [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16)); },
  alpha(h, a) { const [r, g, b] = this.hex(h); return `rgba(${r},${g},${b},${a})`; },

  /* ---------- registry so charts are destroyed when a page re-renders ---------- */
  _live: [],
  make(canvas, config) {
    const ch = new Chart(canvas, config);
    this._live.push(ch);
    return ch;
  },
  destroyAll() { this._live.forEach((c) => c.destroy()); this._live = []; },

  setup() {
    const d = Chart.defaults;
    d.font.family = getComputedStyle(document.body).fontFamily;
    d.font.size = 12;
    d.color = "#5b6576";
    d.borderColor = "#edf0f5";
    d.maintainAspectRatio = false;
    d.animation.duration = 500;
    d.plugins.legend.display = false;
    d.plugins.tooltip.backgroundColor = "#0f1c36";
    d.plugins.tooltip.padding = 10;
    d.plugins.tooltip.cornerRadius = 8;
    d.plugins.tooltip.titleFont = { weight: "600" };
    d.plugins.tooltip.boxPadding = 4;
    d.plugins.tooltip.usePointStyle = true;
    d.elements.bar.borderRadius = 4;
    d.elements.bar.borderSkipped = "start";
    d.elements.line.borderWidth = 2;
    d.elements.line.tension = 0.3;
    d.elements.point.radius = 0;
    d.elements.point.hoverRadius = 5;
    d.scale.grid.color = "#eef1f6";
    d.scale.border = { display: false };
    d.interaction = { mode: "index", intersect: false };
  },

  axisNoGrid: { grid: { display: false }, ticks: { color: "#8a93a3" } },
  axisY: { beginAtZero: true, ticks: { color: "#8a93a3", precision: 0 } },

  /** HTML legend (Chart.js legend is off; we draw our own for consistency). */
  legend(items) {
    return `<div class="legend">${items.map(([label, color]) =>
      `<span><i style="background:${color}"></i>${UI.esc(label)}</span>`).join("")}</div>`;
  },
};
