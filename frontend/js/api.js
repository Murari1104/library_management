/* =========================================================================
   api.js — every call from the browser to the Flask backend goes through here.
   The backend runs the SQL against SQL Server and returns JSON.
   ========================================================================= */

const API = {
  /** Build "?a=1&b=2" from an object, skipping empty values. */
  qs(params = {}) {
    const p = new URLSearchParams();
    Object.entries(params).forEach(([k, v]) => {
      if (v !== undefined && v !== null && v !== "") p.append(k, v);
    });
    const s = p.toString();
    return s ? `?${s}` : "";
  },

  async request(method, url, body) {
    let res;
    try {
      res = await fetch(url, {
        method,
        headers: body ? { "Content-Type": "application/json" } : {},
        body: body ? JSON.stringify(body) : undefined,
      });
    } catch (e) {
      throw new Error("Cannot reach the Librora server. Is `python app.py` still running?");
    }
    let data = null;
    try { data = await res.json(); } catch (_) { /* empty body */ }
    if (!res.ok) {
      const err = new Error((data && data.error) || `Request failed (${res.status})`);
      err.status = res.status;
      throw err;
    }
    return data;
  },

  get(url, params) { return this.request("GET", url + this.qs(params)); },
  post(url, body) { return this.request("POST", url, body || {}); },
  put(url, body) { return this.request("PUT", url, body || {}); },
  del(url) { return this.request("DELETE", url); },

  /** URL for a CSV download with the current filters. */
  exportUrl(name, params) { return `/api/export/${name}.csv` + this.qs(params); },
};
