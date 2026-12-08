import { Controller } from "@hotwired/stimulus"

// Client-side filter and Grid | List view toggle for the projects index.
export default class extends Controller {
  static targets = [ "input", "item", "group", "empty", "viewOption" ]

  connect() {
    this.applyView(this.savedView)
  }

  filter() {
    const query = (this.hasInputTarget ? this.inputTarget.value : "").trim().toLowerCase()
    let visible = 0

    this.itemTargets.forEach((item) => {
      const hay = (item.dataset.projectFilterText || "").toLowerCase()
      const matches = query === "" || hay.includes(query)
      item.hidden = !matches
      if (matches) visible += 1
    })

    this.groupTargets.forEach((group) => {
      const anyVisible = Array.from(group.querySelectorAll("[data-projects-view-target='item']")).some((el) => !el.hidden)
      group.hidden = !anyVisible
    })

    if (this.hasEmptyTarget) {
      this.emptyTarget.hidden = visible > 0 || query === ""
    }
  }

  switchView(event) {
    const mode = event.currentTarget.dataset.viewMode === "grid" ? "grid" : "list"
    try {
      localStorage.setItem("cairn-projects-view", mode)
    } catch {
      // ignore storage errors
    }
    this.applyView(mode)
  }

  applyView(mode) {
    this.element.dataset.projectsView = mode
    this.viewOptionTargets.forEach((button) => {
      const active = button.dataset.viewMode === mode
      button.classList.toggle("segmented__option--active", active)
      button.setAttribute("aria-pressed", active ? "true" : "false")
    })
  }

  get savedView() {
    try {
      return localStorage.getItem("cairn-projects-view") === "grid" ? "grid" : "list"
    } catch {
      return "list"
    }
  }
}
