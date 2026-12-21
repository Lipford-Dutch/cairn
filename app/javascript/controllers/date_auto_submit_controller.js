import { Controller } from "@hotwired/stimulus"

// Submits an inline date form once, on blur or Enter, never on every keystroke.
// Browsers fire `change` on each year digit typed into <input type="date">,
// which would otherwise race multiple saves with partial years (0002, 0020...).
export default class extends Controller {
  static targets = [ "input" ]

  connect() {
    this.savedValue = this.hasInputTarget ? this.inputTarget.value : ""
  }

  submit() {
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
}
