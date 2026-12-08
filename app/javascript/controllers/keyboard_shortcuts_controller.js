import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// Global power keyboard shortcuts (v0.4):
//   ?     opens the keyboard shortcuts cheatsheet <dialog>
//   g <k> two-key chord navigation (1-second window) via Turbo.visit
//   Esc   closes the cheatsheet dialog
// Ignored while typing inside inputs, textareas, selects, contenteditable or lexxy-editor.
export default class extends Controller {
  static targets = [ "dialog" ]
  static values = { routes: Object }

  connect() {
    this.chordPending = false
    this.chordTimer = null
    this.onKeydown = this.onKeydown.bind(this)
    document.addEventListener("keydown", this.onKeydown)
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKeydown)
    this.clearChord()
  }

  onKeydown(event) {
    if (event.defaultPrevented || event.metaKey || event.ctrlKey || event.altKey) return
    if (this.typing(event.target)) return

    if (event.key === "?" && !this.otherModalOpen()) {
      event.preventDefault()
      this.clearChord()
      this.toggle()
      return
    }

    if (this.dialogTarget.open || this.otherModalOpen()) return

    const key = event.key.toLowerCase()
    if (this.chordPending) {
      const destination = this.routesValue[key]
      this.clearChord()
      if (destination) {
        event.preventDefault()
        Turbo.visit(destination)
      }
      return
    }

    if (key === "g" && !event.shiftKey) {
      this.chordPending = true
      this.chordTimer = setTimeout(() => this.clearChord(), 1000)
    }
  }

  toggle() {
    if (this.dialogTarget.open) {
      this.close()
    } else {
      this.open()
    }
  }

  open() {
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
  }

  close() {
    if (this.dialogTarget.open) this.dialogTarget.close()
  }

  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }

  clearChord() {
    this.chordPending = false
    if (this.chordTimer) {
      clearTimeout(this.chordTimer)
      this.chordTimer = null
    }
  }

  otherModalOpen() {
    return Array.from(document.querySelectorAll("dialog[open]")).some((dialog) => dialog !== this.dialogTarget)
  }

  typing(target) {
    return target instanceof Element && Boolean(target.closest("input, textarea, select, lexxy-editor, trix-editor, [contenteditable]"))
  }
}
