import { Controller } from "@hotwired/stimulus"

// The new-comment form stays put through live refreshes (it is permanent),
// so empty it here once a comment is saved.
export default class extends Controller {
  reset(event) {
    if (!event.detail.success) return

    this.element.reset()
    this.element.querySelectorAll("trix-editor").forEach(editor => editor.editor.loadHTML(""))
  }
}
