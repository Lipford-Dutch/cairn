import { Controller } from "@hotwired/stimulus"

// "/" anywhere on the page focuses the header's search box, unless the person
// is typing in a field or the editor.
export default class extends Controller {
  static targets = [ "input" ]

  focus(event) {
    if (event.key !== "/" || event.ctrlKey || event.metaKey || event.altKey) return
    const target = event.target
    if (target.closest("input, textarea, select, lexxy-editor, [contenteditable]")) return

    event.preventDefault()
    this.inputTarget.focus()
    this.inputTarget.select()
  }
}
