import { Controller } from "@hotwired/stimulus"
import { highlightCode } from "lexxy"

// Colours the code blocks (<pre data-language>) in rendered formatted text,
// including text that arrives later by a live update.
export default class extends Controller {
  connect() {
    highlightCode(this.element)
  }
}
