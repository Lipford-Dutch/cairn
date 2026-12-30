import { Controller } from "@hotwired/stimulus"

// Preserves open <details> menus/drawers and in-progress inline form inputs
// across Turbo morph refreshes (e.g., Solid Cable broadcasts on boards and to-dos).
export default class extends Controller {
  connect() {
    this.submittingDetails = new WeakSet()
    this.submittingForms = new WeakSet()

    this.onSubmitStart = (event) => {
      if (event.target.method === "get") return // a search inside an open menu saves nothing
      const form = event.target.closest?.("form")
      if (form) this.submittingForms.add(form)
      const details = event.target.closest?.("details")
      if (details) this.submittingDetails.add(details)
    }

    this.onBeforeMorphAttribute = (event) => {
      const target = event.target
      if (target.tagName === "DETAILS" && event.detail.attributeName === "open" && target.open) {
        if (!this.submittingDetails.has(target)) event.preventDefault()
      }
    }

    this.onBeforeMorphElement = (event) => {
      const current = event.target
      const incoming = event.detail.newElement

      // The server sends closed dialogs with no palette results or draft.
      if (current.tagName === "DIALOG" && current.open) {
        event.preventDefault()
        return
      }

      if (current.tagName === "DETAILS" && current.open && !this.submittingDetails.has(current)) {
        incoming?.setAttribute("open", "")
        return
      }

      // Results loaded into a menu that is open (the "Blocked by" picker).
      if (current.tagName === "TURBO-FRAME" && current.parentElement?.closest("details[open]")) {
        event.preventDefault()
        return
      }

      if (this.shouldPreserveField(current)) {
        event.preventDefault()
      }
    }

    this.onMorph = () => {
      this.submittingDetails = new WeakSet()
      this.submittingForms = new WeakSet()
    }

    document.addEventListener("turbo:submit-start", this.onSubmitStart)
    document.addEventListener("turbo:before-morph-attribute", this.onBeforeMorphAttribute)
    document.addEventListener("turbo:before-morph-element", this.onBeforeMorphElement)
    document.addEventListener("turbo:morph", this.onMorph)
  }

  disconnect() {
    document.removeEventListener("turbo:submit-start", this.onSubmitStart)
    document.removeEventListener("turbo:before-morph-attribute", this.onBeforeMorphAttribute)
    document.removeEventListener("turbo:before-morph-element", this.onBeforeMorphElement)
    document.removeEventListener("turbo:morph", this.onMorph)
  }

  shouldPreserveField(element) {
    if (!element) return false
    const tag = element.tagName
    if (tag === "SELECT") return this.hasUnsavedChoice(element)
    if (tag !== "INPUT" && tag !== "TEXTAREA") return false
    // Keep the draft's original card even if the form action changes.
    if (element.type === "hidden") return element.name === "step[card_id]"
    if (tag === "INPUT" && [ "submit", "button", "reset", "checkbox", "radio" ].includes(element.type)) {
      return false
    }
    if (element.form && this.submittingForms.has(element.form)) return false

    const isFocused = document.activeElement === element
    const hasTypedValue = element.value !== "" && element.value !== element.defaultValue
    return isFocused || hasTypedValue
  }

  // Something other than what the page came with was picked, and not sent yet.
  hasUnsavedChoice(select) {
    if (select.form && this.submittingForms.has(select.form)) return false

    const options = Array.from(select.options)
    const original = options.findIndex((option) => option.defaultSelected)
    return select.selectedIndex !== Math.max(original, 0)
  }
}
