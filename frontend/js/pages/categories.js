/* =========================================================================
   Categories — cards with live statistics, add / edit / delete.
   ========================================================================= */
window.Pages = window.Pages || {};

Pages.categories = {
  title: "Categories",

  async render(root) {
    root.innerHTML = `
      <div class="page-head">
        <div><h1>Categories</h1><p>Genres in the collection with titles, copies, borrowings and reach.</p></div>
        <div class="actions"><button class="btn btn-primary" id="addCat"><i class="bi bi-plus-lg"></i> Add category</button></div>
      </div>
      <div class="grid g-3" id="catGrid">${Array(6).fill(`<div class="card-x">${UI.skeleton(200)}</div>`).join("")}</div>`;
    UI.$("#addCat").onclick = () => this.edit();
    await this.load();
  },

  async load() {
    const rows = await UI.categories(true);
    const total = rows.reduce((a, r) => a + r.Borrowings, 0) || 1;
    UI.$("#catGrid").innerHTML = rows.map((c) => `
      <div class="card-x catcard">
        <div class="d-flex align-items-start gap-2">
          <span class="ag-swatch mt-2" style="background:${Charts.catColor(c.CategoryName)}"></span>
          <div class="flex-grow-1"><div class="cat-name">${UI.esc(c.CategoryName)}</div>
            <div class="hint">${UI.pct((100 * c.Borrowings) / total)} of all borrowings · ${UI.num(c.Last90Days)} in last 90 days</div></div>
          <div class="dropdown">
            <button class="btn btn-ghost btn-icon btn-sm" data-bs-toggle="dropdown"><i class="bi bi-three-dots"></i></button>
            <ul class="dropdown-menu dropdown-menu-end shadow-sm">
              <li><a class="dropdown-item" href="#" data-edit="${c.CategoryID}"><i class="bi bi-pencil me-2"></i>Edit</a></li>
              <li><a class="dropdown-item" href="#/books" onclick="Pages.books.f.category='${c.CategoryID}'"><i class="bi bi-journal-bookmark me-2"></i>View books</a></li>
              <li><hr class="dropdown-divider"></li>
              <li><a class="dropdown-item text-danger" href="#" data-del="${c.CategoryID}"><i class="bi bi-trash me-2"></i>Delete</a></li>
            </ul>
          </div>
        </div>
        <div class="cat-desc">${UI.esc(c.Description || "No description.")}</div>
        <div class="cat-stats">
          <div><b>${UI.num(c.Titles)}</b><span>Titles</span></div>
          <div><b>${UI.num(c.Borrowings)}</b><span>Borrowings</span></div>
          <div><b>${UI.num(c.UniqueReaders)}</b><span>Readers</span></div>
        </div>
        <div class="d-flex justify-content-between hint"><span>${UI.num(c.Copies)} copies</span><span>${UI.num(c.OnLoan)} on loan now</span></div>
      </div>`).join("") || UI.empty("No categories yet.");

    UI.$$("[data-edit]").forEach((a) => a.onclick = (e) => { e.preventDefault(); this.edit(rows.find((r) => r.CategoryID == a.dataset.edit)); });
    UI.$$("[data-del]").forEach((a) => a.onclick = (e) => { e.preventDefault(); this.remove(rows.find((r) => r.CategoryID == a.dataset.del)); });
  },

  edit(c) {
    const isNew = !c;
    UI.form({
      title: isNew ? "Add category" : `Edit ${c.CategoryName}`,
      submitLabel: isNew ? "Add category" : "Save changes",
      values: c || {},
      fields: [
        { name: "CategoryName", label: "Name", required: true, col: 12 },
        { name: "Description", label: "Description", type: "textarea", col: 12 },
      ],
      onSubmit: async (v) => {
        if (isNew) await API.post("/api/categories", v);
        else await API.put(`/api/categories/${c.CategoryID}`, v);
        UI.toast(isNew ? "Category added" : "Category updated");
        this.load();
      },
    });
  },

  async remove(c) {
    const ok = await UI.confirm({ title: `Delete ${c.CategoryName}?`,
      text: c.Titles ? `${c.Titles} books belong to this category, so it can't be deleted until they are moved.` : "This empty category will be removed permanently." });
    if (!ok) return;
    try { await API.del(`/api/categories/${c.CategoryID}`); UI.toast("Category deleted"); this.load(); }
    catch (err) { UI.toast(err.message, "err"); }
  },
};
