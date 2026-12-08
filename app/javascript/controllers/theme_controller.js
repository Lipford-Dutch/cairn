import { Controller } from "@hotwired/stimulus"

// Switches Cairn between system, light, and dark themes, persisting the choice
// in localStorage("cairn-theme") so the inline <head> script restores it before paint.
// Every switcher on the page (the account menu, the profile page) stays in step
// through the "cairn:theme-change" event.
export default class extends Controller {
  static targets = [ "option" ]

  connect() {
    this.sync = this.sync.bind(this)
    window.addEventListener("cairn:theme-change", this.sync)
    this.sync()
  }

  disconnect() {
    window.removeEventListener("cairn:theme-change", this.sync)
  }

  choose(event) {
    const mode = event.currentTarget.dataset.themeMode
    try {
      if (mode === "light" || mode === "dark") {
        localStorage.setItem("cairn-theme", mode)
      } else {
        localStorage.removeItem("cairn-theme")
      }
    } catch {
      // ignore storage errors; the choice still applies to this page
    }
    if (mode === "light" || mode === "dark") {
      document.documentElement.dataset.theme = mode
    } else {
      delete document.documentElement.dataset.theme
    }
    window.dispatchEvent(new CustomEvent("cairn:theme-change"))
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
