import { Controller } from "@hotwired/stimulus"

// Client-side board filter by card text, assignee, label, on-hold, and overdue status.
// The filter lives in the address (?q=, assignee=, label=, hold=1, overdue=1):
// the server renders the controls from it, so a link opens the board filtered
// and a live refresh (which morphs the page from the same address) keeps it.
// A morph puts the tiles back as the server rendered them, so it is re-applied.
export default class extends Controller {
  static targets = [ "query", "assignee", "label", "milestone", "onHold", "overdue", "clear" ]

  connect() {
    this.reapply = () => this.filter()
    document.addEventListener("turbo:morph", this.reapply)
    this.filter()
  }

  disconnect() {
    document.removeEventListener("turbo:morph", this.reapply)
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
    if (!this.hasQueryTarget) return // Table and Calendar views have their own

    const state = this.state
    const query = state.q.toLowerCase()
    const active = query !== "" || state.assignee !== "" || state.label !== "" || state.milestone !== "" || state.hold || state.overdue

    if (this.hasClearTarget) this.clearTarget.hidden = !active
    this.writeAddress(state)

    this.element.querySelectorAll(".board-column[data-collapse-key]").forEach((column) => {
      const cards = Array.from(column.querySelectorAll(".card-tile"))
      let visible = 0

      cards.forEach((card) => {
        const text = (card.dataset.cardSearch || "").toLowerCase()
        const assignees = (card.dataset.cardAssignees || "").split(",").filter(Boolean)
        const labels = (card.dataset.cardLabels || "").split(",").filter(Boolean)
        const milestone = card.dataset.cardMilestone || ""
        const onHold = card.dataset.cardOnHold === "true"
        const overdue = card.dataset.cardOverdue === "true"

        const textMatch = query === "" || text.includes(query)
        const assigneeMatch =
          state.assignee === "" ||
          (state.assignee === "unassigned" && assignees.length === 0) ||
          assignees.includes(state.assignee)
        const labelMatch =
          state.label === "" ||
          (state.label === "unlabeled" && labels.length === 0) ||
          labels.includes(state.label)
        const milestoneMatch =
          state.milestone === "" ||
          (state.milestone === "none" && milestone === "") ||
          milestone === state.milestone
        const holdMatch = !state.hold || onHold
        const overdueMatch = !state.overdue || overdue

        const show = textMatch && assigneeMatch && labelMatch && milestoneMatch && holdMatch && overdueMatch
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
    if (this.hasMilestoneTarget) this.milestoneTarget.value = ""
    if (this.hasOnHoldTarget) this.setButtonState(this.onHoldTarget, false)
    if (this.hasOverdueTarget) this.setButtonState(this.overdueTarget, false)
    this.filter()
  }

  get state() {
    return {
      q: (this.hasQueryTarget ? this.queryTarget.value : "").trim(),
      assignee: this.hasAssigneeTarget ? this.assigneeTarget.value : "",
      label: this.hasLabelTarget ? this.labelTarget.value : "",
      milestone: this.hasMilestoneTarget ? this.milestoneTarget.value : "",
      hold: this.hasOnHoldTarget && this.onHoldTarget.getAttribute("aria-pressed") === "true",
      overdue: this.hasOverdueTarget && this.overdueTarget.getAttribute("aria-pressed") === "true"
    }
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
