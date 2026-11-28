import { Controller } from "@hotwired/stimulus"

// Quick add at the bottom of a list: once a to-do is saved, empty the field
// and keep the cursor there for the next one.
export default class extends Controller {
  static targets = [ "title" ]

  reset(event) {
    if (!event.detail.success) return

    this.element.reset()
    this.titleTarget.focus()
  }
}
