import { Controller } from "@hotwired/stimulus"

// Switches Cairn between system, light, and dark themes, persisting the choice
// in localStorage("cairn-theme") so the inline <head> script restores it before paint.
export default class extends Controller {
  static targets = [ "option" ]

  connect() {
    this.sync()
  }

  choose(event) {
    const mode = event.currentTarget.dataset.themeMode
    try {
      if (mode === "light" || mode === "dark") {
        localStorage.setItem("cairn-theme", mode)
        document.documentElement.dataset.theme = mode
      } else {
        localStorage.removeItem("cairn-theme")
        delete document.documentElement.dataset.theme
      }
    } catch {
      if (mode === "light" || mode === "dark") {
        document.documentElement.dataset.theme = mode
      } else {
        delete document.documentElement.dataset.theme
      }
    }
    this.sync()
  }

  sync() {
    const current = this.currentMode
    this.optionTargets.forEach((button) => {
      const active = button.dataset.themeMode === current
      button.classList.toggle("segmented__option--active", active)
      button.setAttribute("aria-pressed", active ? "true" : "false")
    })
  }

  get currentMode() {
    const attr = document.documentElement.dataset.theme
    if (attr === "light" || attr === "dark") return attr
    return "system"
  }
}
