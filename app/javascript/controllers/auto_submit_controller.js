import { Controller } from "@hotwired/stimulus"

// Submits a form automatically when an inline rail control changes.
export default class extends Controller {
  submit() {
    this.element.requestSubmit()
  }
}
