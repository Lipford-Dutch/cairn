import { Controller } from "@hotwired/stimulus"

// A Grid | List toggle kept in localStorage. A page's controller extends this
// and says where its choice is kept, which view it opens with, and the data
// attribute its styles read.
export default class ViewToggleController extends Controller {
  static targets = [ "viewOption" ]

  connect() {
    this.applyView(this.savedView)
  }

  switchView(event) {
    const mode = this.knownView(event.currentTarget.dataset.viewMode)
    try {
      localStorage.setItem(this.constructor.viewStorageKey, mode)
    } catch {
      // Storage may be blocked; the view still changes for this page.
    }
    this.applyView(mode)
  }

  applyView(mode) {
    this.element.dataset[this.constructor.viewAttribute] = mode
    this.viewOptionTargets.forEach((button) => {
      const active = button.dataset.viewMode === mode
      button.classList.toggle("segmented__option--active", active)
      button.setAttribute("aria-pressed", active ? "true" : "false")
    })
  }

  get savedView() {
    try {
      return this.knownView(localStorage.getItem(this.constructor.viewStorageKey))
    } catch {
      return this.constructor.defaultView
    }
  }

  knownView(mode) {
    return [ "grid", "list" ].includes(mode) ? mode : this.constructor.defaultView
  }
}
