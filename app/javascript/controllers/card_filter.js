import { Controller } from "@hotwired/stimulus"

// The filter bar of a board's Board and Table views (boards/_filter): card
// text, assignee, label, milestone, on hold and overdue. The filter lives in
// the address (?q=, assignee=, label=, milestone=, hold=1, overdue=1): the
// server renders the controls from it, so a link opens the board filtered and
// a live refresh (which morphs the page from the same address) keeps it. A
// morph puts the cards back as the server rendered them, so it is re-applied.
// Each view's controller says in show(matches, active) what it hides.
export default class CardFilterController extends Controller {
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
    if (!this.hasQueryTarget) return // board-filter is on the Table and Calendar pages too, without a bar

    const state = this.state
    const active = Object.values(state).some(Boolean)
    if (this.hasClearTarget) this.clearTarget.hidden = !active
    this.writeAddress(state)
    this.show((card) => this.matches(card, state), active)
  }

  // Whether a tile or row, by the data attributes both carry, passes the filter.
  matches({ dataset }, { q, assignee, label, milestone, hold, overdue }) {
    const assignees = (dataset.cardAssignees || "").split(",").filter(Boolean)
    const labels = (dataset.cardLabels || "").split(",").filter(Boolean)
    const cardMilestone = dataset.cardMilestone || ""

    return (q === "" || (dataset.cardSearch || "").toLowerCase().includes(q.toLowerCase())) &&
      (assignee === "" || (assignee === "unassigned" && assignees.length === 0) || assignees.includes(assignee)) &&
      (label === "" || (label === "unlabeled" && labels.length === 0) || labels.includes(label)) &&
      (milestone === "" || (milestone === "none" && cardMilestone === "") || cardMilestone === milestone) &&
      (!hold || dataset.cardOnHold === "true") &&
      (!overdue || dataset.cardOverdue === "true")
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
    if (url.href !== window.location.href) {
      window.history.replaceState(window.history.state, "", url)
      this.dispatch("change", { prefix: "card-filter" })
    }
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
