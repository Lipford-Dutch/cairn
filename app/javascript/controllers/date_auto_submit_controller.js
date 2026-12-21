import { Controller } from "@hotwired/stimulus"

// Submits an inline date form once: on blur, Enter, or 500ms after a complete
// change (cleared or a 4-digit year >= 1000). Partial years while typing
// (0002, 0020, 0202) are ignored, and rapid changes collapse into one save.
export default class extends Controller {
  static targets = [ "input" ]

  connect() {
    this.savedValue = this.hasInputTarget ? this.inputTarget.value : ""
    this.timer = null
  }

  disconnect() {
    this.clearTimer()
  }

  schedule() {
    this.clearTimer()
    if (!this.hasInputTarget) return
    if (this.inputTarget.validity.badInput) return

    const value = this.inputTarget.value
    if (value === this.savedValue) return
    if (!this.completeValue(value)) return

    this.timer = setTimeout(() => {
      this.timer = null
      this.submit()
    }, 500)
  }

  submit() {
    this.clearTimer()
    if (!this.hasInputTarget) return
    if (this.inputTarget.validity.badInput) return
    if (this.inputTarget.value === this.savedValue) return

    this.savedValue = this.inputTarget.value
    this.element.requestSubmit()
  }

  submitOnEnter(event) {
    event.preventDefault()
    this.submit()
  }

  clearTimer() {
    if (this.timer) {
      clearTimeout(this.timer)
      this.timer = null
    }
  }

  completeValue(value) {
    if (value === "") return true
    const match = /^(\d{4})-\d{2}-\d{2}$/.exec(value)
    return Boolean(match && Number(match[1]) >= 1000)
  }
}
