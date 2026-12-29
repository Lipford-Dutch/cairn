import CardFilterController from "controllers/card_filter"

// The board's Table view: sorts rows by a column's data-sort-value when its
// header is clicked (again to reverse), and hides rows not matching the filter.
export default class extends CardFilterController {
  static targets = [ "body", "row", "header", "count", "none" ]

  sort(event) {
    const button = event.currentTarget
    const index = Number(button.dataset.index)
    const numeric = button.dataset.type === "number"
    const header = button.closest("th")
    const ascending = header.getAttribute("aria-sort") !== "ascending"

    this.headerTargets.forEach((th) => th.setAttribute("aria-sort", "none"))
    header.setAttribute("aria-sort", ascending ? "ascending" : "descending")

    const rows = [ ...this.rowTargets ]
    rows.sort((a, b) => {
      const left = a.cells[index].dataset.sortValue || ""
      const right = b.cells[index].dataset.sortValue || ""
      const order = numeric ? Number(left) - Number(right) : left.localeCompare(right)
      return ascending ? order : -order
    })
    rows.forEach((row) => this.bodyTarget.appendChild(row))
  }

  show(matches) {
    let shown = 0
    this.rowTargets.forEach((row) => {
      row.hidden = !matches(row)
      if (!row.hidden) shown += 1
    })
    if (this.hasCountTarget) this.countTarget.textContent = `${shown} ${shown === 1 ? "card" : "cards"}`
    if (this.hasNoneTarget) this.noneTarget.hidden = shown > 0
  }
}
