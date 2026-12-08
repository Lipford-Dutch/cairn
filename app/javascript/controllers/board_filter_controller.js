import { Controller } from "@hotwired/stimulus"

// Client-side board filter by card text and assignee.
export default class extends Controller {
  static targets = [ "query", "assignee", "clear" ]

  filter() {
    const query = (this.hasQueryTarget ? this.queryTarget.value : "").trim().toLowerCase()
    const assignee = this.hasAssigneeTarget ? this.assigneeTarget.value : ""
    const active = query !== "" || assignee !== ""

    if (this.hasClearTarget) this.clearTarget.hidden = !active

    this.element.querySelectorAll(".board-column[data-collapse-key]").forEach((column) => {
      const cards = Array.from(column.querySelectorAll(".card-tile"))
      let visible = 0

      cards.forEach((card) => {
        const text = (card.dataset.cardSearch || "").toLowerCase()
        const assignees = (card.dataset.cardAssignees || "").split(",").filter(Boolean)
        const textMatch = query === "" || text.includes(query)
        const assigneeMatch =
          assignee === "" ||
          (assignee === "unassigned" && assignees.length === 0) ||
          assignees.includes(assignee)

        const show = textMatch && assigneeMatch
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
    this.filter()
  }
}
