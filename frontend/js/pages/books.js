/* =========================================================================
   Book Inventory — live availability, popularity, add / edit / delete.
   ========================================================================= */
window.Pages = window.Pages || {};

Pages.books = {
  title: "Book Inventory",
  f: { search: "", category: "", availability: "" },

  async render(root) {
    root.innerHTML = `
      <div class="page-head">
        <div><h1>Book inventory</h1><p>Copies on the shelf are calculated live: total copies minus books currently issued.</p></div>
        <div class="actions"><button class="btn btn-primary" id="addBook"><i class="bi bi-plus-lg"></i> Add book</button></div>
      </div>
      <div class="card-x filterbar">
        <div class="f search"><label>Search</label><i class="bi bi-search" style="top:auto;bottom:10px;transform:none"></i>
          <input class="form-control" id="bSearch" placeholder="Title, author or ISBN" value="${UI.esc(this.f.search)}"></div>
        <div class="f"><label>Category</label><select class="form-select" id="bCat">${await UI.categoryOptions()}</select></div>
        <div class="f"><label>Availability</label><select class="form-select" id="bAvail">
          <option value="">All books</option><option value="available">On the shelf</option><option value="out">All copies out</option><option value="never">Never borrowed</option></select></div>
        <div class="ms-auto hint align-self-center" id="bCount"></div>
      </div>
      <div class="card-x"><div class="table-wrap tall" id="bTable">${UI.skeleton(400)}</div></div>`;
    UI.$("#bCat").value = this.f.category;
    UI.$("#bAvail").value = this.f.availability;
    UI.$("#bSearch").oninput = UI.debounce((e) => { this.f.search = e.target.value; this.load(); }, 250);
    UI.$("#bCat").onchange = (e) => { this.f.category = e.target.value; this.load(); };
    UI.$("#bAvail").onchange = (e) => { this.f.availability = e.target.value; this.load(); };
    UI.$("#addBook").onclick = () => this.edit();
    await this.load();
  },

  async load() {
    const rows = await API.get("/api/books", this.f);
    this.rows = rows;
    UI.$("#bCount").textContent = `${rows.length} title${rows.length === 1 ? "" : "s"} · ${UI.num(rows.reduce((a, r) => a + r.TotalCopies, 0))} copies`;
    UI.$("#bTable").innerHTML = rows.length ? `<table class="table-x">
      <thead><tr><th>Title</th><th>Category</th><th>ISBN</th><th class="r">Year</th><th>Availability</th><th class="r">Times borrowed</th><th class="r">Readers</th><th></th></tr></thead>
      <tbody>${rows.map((b) => {
        const pctAvail = b.TotalCopies ? (100 * b.CopiesAvailable) / b.TotalCopies : 0;
        const tone = b.CopiesAvailable <= 0 ? "var(--bad)" : pctAvail < 40 ? "var(--warn)" : "var(--good)";
        return `<tr>
        <td><div class="cell-main">${UI.esc(b.Title)}</div><div class="cell-sub">${UI.esc(b.Author)}${b.Publisher ? " · " + UI.esc(b.Publisher) : ""}</div></td>
        <td><span class="chip"><span class="sw" style="background:${Charts.catColor(b.CategoryName)}"></span>${UI.esc(b.CategoryName)}</span></td>
        <td class="num text-secondary small">${UI.esc(b.ISBN)}</td>
        <td class="r num">${b.PublishedYear || "–"}</td>
        <td style="min-width:150px"><div class="d-flex justify-content-between small"><span><b class="num">${b.CopiesAvailable}</b> of ${b.TotalCopies} on shelf</span></div>
          <div class="share-bar mt-1"><span style="width:${pctAvail}%;background:${tone}"></span></div></td>
        <td class="r num"><b>${UI.num(b.TimesBorrowed)}</b>${b.TimesBorrowed ? "" : ` <span class="status muted ms-1">never</span>`}</td>
        <td class="r num">${UI.num(b.UniqueReaders)}</td>
        <td class="r text-nowrap"><button class="btn btn-ghost btn-icon btn-sm" data-edit="${b.BookID}" title="Edit"><i class="bi bi-pencil"></i></button>
          <button class="btn btn-ghost btn-icon btn-sm" data-del="${b.BookID}" title="Delete"><i class="bi bi-trash"></i></button></td></tr>`;
      }).join("")}</tbody></table>` : UI.empty("No books match these filters.", "bi-journal-x");

    UI.$$("[data-edit]", UI.$("#bTable")).forEach((btn) => btn.onclick = () => this.edit(rows.find((r) => r.BookID == btn.dataset.edit)));
    UI.$$("[data-del]", UI.$("#bTable")).forEach((btn) => btn.onclick = () => this.remove(rows.find((r) => r.BookID == btn.dataset.del)));
  },

  async edit(b) {
    const isNew = !b;
    const cats = await UI.categories();
    UI.form({
      title: isNew ? "Add book" : `Edit "${b.Title}"`,
      submitLabel: isNew ? "Add book" : "Save changes",
      values: b || { TotalCopies: 1, CategoryID: cats[0] && cats[0].CategoryID },
      fields: [
        { name: "Title", label: "Title", required: true, col: 12 },
        { name: "Author", label: "Author", required: true },
        { name: "ISBN", label: "ISBN", required: true, placeholder: "978-…" },
        { name: "CategoryID", label: "Category", type: "select", required: true, options: cats.map((c) => ({ value: c.CategoryID, label: c.CategoryName })) },
        { name: "Publisher", label: "Publisher" },
        { name: "PublishedYear", label: "Published year", type: "number", min: 1450, max: new Date().getFullYear() + 1, col: 3 },
        { name: "TotalCopies", label: "Total copies", type: "number", required: true, min: 0, max: 500, col: 3,
          help: isNew ? "" : `${b.CopiesIssued} currently issued` },
      ],
      onSubmit: async (v) => {
        if (isNew) await API.post("/api/books", v);
        else await API.put(`/api/books/${b.BookID}`, v);
        UI.toast(isNew ? "Book added" : "Book updated");
        UI._cats = null;
        this.load();
      },
    });
  },

  async remove(b) {
    const ok = await UI.confirm({ title: `Delete "${b.Title}"?`, text: b.TimesBorrowed
      ? "This book has borrowing history, so SQL Server will refuse to delete it. Set total copies to 0 to withdraw it instead."
      : "This book has never been borrowed and will be permanently removed." });
    if (!ok) return;
    try { await API.del(`/api/books/${b.BookID}`); UI.toast("Book deleted"); this.load(); }
    catch (err) { UI.toast(err.message, "err"); }
  },
};
