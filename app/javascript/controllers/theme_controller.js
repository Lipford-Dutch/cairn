import { Controller } from "@hotwired/stimulus"

const MODES = [ "system", "dark", "light" ]
const NAMES = { system: "System", dark: "Dark", light: "Light" }
const CHANGE = "cairn:theme-change"

// Switches Cairn between system, light and dark themes, persisting the choice
// in localStorage("cairn-theme") so the inline <head> script restores it
// before paint. Used by the System | Light | Dark buttons in the account menu
// and profile page (option targets, #choose) and the top bar's one-click toggle
// (the toggle target, #cycle: System, then Dark, then Light). Each instance
// tells the others through a window event, and other tabs through storage.
export default class extends Controller {
  static targets = [ "option", "toggle" ]

  connect() {
    this.sync = this.sync.bind(this)
    this.onStorage = this.onStorage.bind(this)
    window.addEventListener(CHANGE, this.sync)
    window.addEventListener("storage", this.onStorage)
    const mode = currentMode()
    setTheme(mode === "system" ? null : mode)
    this.sync()
  }

  disconnect() {
    window.removeEventListener(CHANGE, this.sync)
    window.removeEventListener("storage", this.onStorage)
  }

  choose(event) {
    this.apply(event.currentTarget.dataset.themeMode)
  }

  cycle() {
    this.apply(nextMode(currentMode()))
  }

  apply(mode) {
    const explicit = mode === "light" || mode === "dark"
    try {
      if (explicit) {
        localStorage.setItem("cairn-theme", mode)
      } else {
        localStorage.removeItem("cairn-theme")
      }
    } catch {
      // Storage may be blocked; the choice still holds for this page.
    }
    setTheme(explicit ? mode : null)
    window.dispatchEvent(new CustomEvent(CHANGE, { detail: { mode: currentMode() } }))
  }

  onStorage(event) {
    if (event.key !== "cairn-theme") return
    const mode = event.newValue
    setTheme(mode === "light" || mode === "dark" ? mode : null)
    this.sync()
  }

  sync() {
    const current = currentMode()
    this.optionTargets.forEach((button) => {
      const active = button.dataset.themeMode === current
      button.classList.toggle("segmented__option--active", active)
      button.setAttribute("aria-pressed", active ? "true" : "false")
    })
    this.toggleTargets.forEach((button) => {
      const label = `Theme: ${NAMES[current]}. Switch to ${NAMES[nextMode(current)]}`
      button.setAttribute("aria-label", label)
      button.title = label
      button.dataset.themeCurrent = current
    })
  }
}

function currentMode() {
  const attr = document.documentElement.dataset.theme
  return attr === "light" || attr === "dark" ? attr : "system"
}

function nextMode(mode) {
  return MODES[(MODES.indexOf(mode) + 1) % MODES.length]
}

// Sets the explicit theme on <html> (or clears it for the system's), and the
// browser chrome's color to match.
function setTheme(mode) {
  const root = document.documentElement
  if (mode) {
    root.dataset.theme = mode
  } else {
    delete root.dataset.theme
  }
  document.querySelectorAll("meta[name='theme-color']").forEach((meta) => {
    if (!meta.dataset.media) meta.dataset.media = meta.getAttribute("media") || ""
    const light = meta.dataset.media.includes("light")
    if (mode) {
      meta.setAttribute("media", (mode === "light") === light ? "all" : "not all")
    } else {
      meta.setAttribute("media", meta.dataset.media)
    }
  })
}
