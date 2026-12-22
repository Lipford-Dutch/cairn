import { Controller } from "@hotwired/stimulus"
import { highlightCode } from "lexxy"

// Colours the code blocks (<pre data-language>) in rendered formatted text,
// including text that arrives later by a live update or a morph, which puts
// the plain code back.
export default class extends Controller {
  connect() {
    this.highlight()
    this.onMorph = (event) => { if (event.target === this.element) this.highlight() }
    this.element.addEventListener("turbo:morph-element", this.onMorph)
  }

  disconnect() {
    this.element.removeEventListener("turbo:morph-element", this.onMorph)
  }

  highlight() {
    highlightCode(this.element)
  }
}
