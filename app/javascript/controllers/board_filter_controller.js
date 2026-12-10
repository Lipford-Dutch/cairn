import { Controller } from "@hotwired/stimulus"

// Client-side board filter by card text, assignee, label, on-hold, and overdue status.
export default class extends Controller {
  static targets = [ "query", "assignee", "label", "onHold", "overdue", "clear" ]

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

    this.element.querySelectorAll(".board-column[data-collapse-key]").forEach((column) => {
      const cards = Array.from(column.querySelectorAll(".card-tile"))
      let visible = 0

      cards.forEach((card) => {
        const text = (card.dataset.cardSearch || "").toLowerCase()
        const assignees = (card.dataset.cardAssignees || "").split(",").filter(Boolean)
        const labels = (card.dataset.cardLabels || "").split(",").filter(Boolean)
        const onHold = card.dataset.cardOnHold === "true"
        const overdue = card.dataset.cardOverdue === "true"

        const textMatch = query === "" || text.includes(query)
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

        const show = textMatch && assigneeMatch && labelMatch && holdMatch && overdueMatch
        card.hidden = !show
        if (show) visible += 1
      })

      const countEl = column.querySelector(".board-column__count")
      if (countEl) {
        countEl.textContent = active ? `${visible}/${cards.length}` : `${cards.length}`
      }
    })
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
