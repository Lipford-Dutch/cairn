import { Controller } from "@hotwired/stimulus"

// The board's Table view: sorts rows by a column's data-sort-value when its
// header is clicked (again to reverse), and hides rows not matching the filters.
export default class extends Controller {
  static targets = [ "query", "assignee", "label", "onHold", "overdue", "clear", "body", "row", "header", "count", "none" ]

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

  toggleOnHold() {
    this.toggleButton(this.onHoldTarget)
    this.filter()
  }

  toggleOverdue() {
    this.toggleButton(this.overdueTarget)
    this.filter()
  }

  filter() {
    const query = (this.hasQueryTarget ? this.queryTarget.value : "").trim().toLowerCase()
    const assignee = this.hasAssigneeTarget ? this.assigneeTarget.value : ""
    const label = this.hasLabelTarget ? this.labelTarget.value : ""
    const onlyOnHold = this.hasOnHoldTarget && this.onHoldTarget.getAttribute("aria-pressed") === "true"
    const onlyOverdue = this.hasOverdueTarget && this.overdueTarget.getAttribute("aria-pressed") === "true"
    const active = query !== "" || assignee !== "" || label !== "" || onlyOnHold || onlyOverdue

    if (this.hasClearTarget) this.clearTarget.hidden = !active

    let shown = 0
    this.rowTargets.forEach((row) => {
      const assignees = (row.dataset.cardAssignees || "").split(",").filter(Boolean)
      const labels = (row.dataset.cardLabels || "").split(",").filter(Boolean)
      const onHold = row.dataset.cardOnHold === "true"
      const overdue = row.dataset.cardOverdue === "true"

      const textMatch = query === "" || row.textContent.toLowerCase().includes(query)
      const assigneeMatch =
        assignee === "" ||
        (assignee === "unassigned" && assignees.length === 0) ||
        assignees.includes(assignee)
      const labelMatch =
        label === "" ||
        (label === "unlabeled" && labels.length === 0) ||
        labels.includes(label)
      const holdMatch = !onlyOnHold || onHold
      const overdueMatch = !onlyOverdue || overdue

      const match = textMatch && assigneeMatch && labelMatch && holdMatch && overdueMatch
      row.hidden = !match
      if (match) shown += 1
    })
    if (this.hasCountTarget) this.countTarget.textContent = `${shown} ${shown === 1 ? "card" : "cards"}`
    if (this.hasNoneTarget) this.noneTarget.hidden = shown > 0
  }

  clear() {
    if (this.hasQueryTarget) this.queryTarget.value = ""
    if (this.hasAssigneeTarget) this.assigneeTarget.value = ""
    if (this.hasLabelTarget) this.labelTarget.value = ""
    if (this.hasOnHoldTarget) this.setButtonState(this.onHoldTarget, false)
    if (this.hasOverdueTarget) this.setButtonState(this.overdueTarget, false)
    this.filter()
  }

  toggleButton(button) {
    const next = button.getAttribute("aria-pressed") !== "true"
    this.setButtonState(button, next)
  }

  setButtonState(button, pressed) {
    button.setAttribute("aria-pressed", pressed ? "true" : "false")
    button.classList.toggle("is-active", pressed)
  }
}
