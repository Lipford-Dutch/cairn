import { Controller } from "@hotwired/stimulus"

// The board's Table view: sorts rows by a column's data-sort-value when its
// header is clicked (again to reverse), and hides rows not matching the filters.
// The filter lives in the address as on the Board view (?q=, assignee=,
// label=, hold=1, overdue=1), and is re-applied after a live refresh.
export default class extends Controller {
  static targets = [ "query", "assignee", "label", "milestone", "onHold", "overdue", "clear", "body", "row", "header", "count", "none" ]

  connect() {
    this.reapply = () => this.filter()
    document.addEventListener("turbo:morph", this.reapply)
    this.filter()
  }

  disconnect() {
    document.removeEventListener("turbo:morph", this.reapply)
  }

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
    const query = (this.hasQueryTarget ? this.queryTarget.value : "").trim()
    const assignee = this.hasAssigneeTarget ? this.assigneeTarget.value : ""
    const label = this.hasLabelTarget ? this.labelTarget.value : ""
    const milestone = this.hasMilestoneTarget ? this.milestoneTarget.value : ""
    const onlyOnHold = this.hasOnHoldTarget && this.onHoldTarget.getAttribute("aria-pressed") === "true"
    const onlyOverdue = this.hasOverdueTarget && this.overdueTarget.getAttribute("aria-pressed") === "true"
    const active = query !== "" || assignee !== "" || label !== "" || milestone !== "" || onlyOnHold || onlyOverdue

    if (this.hasClearTarget) this.clearTarget.hidden = !active
    this.writeAddress({ q: query, assignee, label, milestone, hold: onlyOnHold, overdue: onlyOverdue })

    let shown = 0
    this.rowTargets.forEach((row) => {
      const assignees = (row.dataset.cardAssignees || "").split(",").filter(Boolean)
      const labels = (row.dataset.cardLabels || "").split(",").filter(Boolean)
      const cardMilestone = row.dataset.cardMilestone || ""
      const onHold = row.dataset.cardOnHold === "true"
      const overdue = row.dataset.cardOverdue === "true"

      // The row's own words only, not the column menu inside it.
      const textMatch = query === "" || (row.dataset.cardSearch || "").toLowerCase().includes(query.toLowerCase())
      const assigneeMatch =
        assignee === "" ||
        (assignee === "unassigned" && assignees.length === 0) ||
        assignees.includes(assignee)
      const labelMatch =
        label === "" ||
        (label === "unlabeled" && labels.length === 0) ||
        labels.includes(label)
      const milestoneMatch =
        milestone === "" ||
        (milestone === "none" && cardMilestone === "") ||
        cardMilestone === milestone
      const holdMatch = !onlyOnHold || onHold
      const overdueMatch = !onlyOverdue || overdue

      const match = textMatch && assigneeMatch && labelMatch && milestoneMatch && holdMatch && overdueMatch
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
    if (this.hasMilestoneTarget) this.milestoneTarget.value = ""
    if (this.hasOnHoldTarget) this.setButtonState(this.onHoldTarget, false)
    if (this.hasOverdueTarget) this.setButtonState(this.overdueTarget, false)
    this.filter()
  }

  // Replaces the address without a visit, keeping Turbo's history state and
  // every other parameter (view, card).
  writeAddress({ q, assignee, label, milestone, hold, overdue }) {
    const url = new URL(window.location.href)
    const set = (name, value) => value ? url.searchParams.set(name, value) : url.searchParams.delete(name)
    set("q", q)
    set("assignee", assignee)
    set("label", label)
    set("milestone", milestone)
    set("hold", hold ? "1" : "")
    set("overdue", overdue ? "1" : "")
    if (url.href !== window.location.href) window.history.replaceState(window.history.state, "", url)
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
