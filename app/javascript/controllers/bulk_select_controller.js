import { Controller } from "@hotwired/stimulus"

// Select mode on a board or a to-do list: the Select button shows a checkbox
// on each card or to-do, and the bulk bar at the bottom while any is ticked.
// The checkboxes belong to the bar's form (form="..."), so submitting sends
// the ticked ids with no script. A live refresh morphs the page, so the mode
// is put back afterwards.
export default class extends Controller {
  static targets = [ "toggle", "bar", "count", "box" ]

  connect() {
    this.selecting = false
    this.reapply = () => this.render()
    document.addEventListener("turbo:morph", this.reapply)
  }

  disconnect() {
    document.removeEventListener("turbo:morph", this.reapply)
  }

  toggle() {
    this.selecting = !this.selecting
    if (!this.selecting) this.uncheckAll()
    this.render()
  }

  clear() {
    this.uncheckAll()
    this.selecting = false
    this.render()
  }

  count() {
    this.render()
  }

  uncheckAll() {
    this.boxTargets.forEach((box) => { box.checked = false })
  }

  render() {
    const ticked = this.boxTargets.filter((box) => box.checked).length
    this.element.classList.toggle("is-selecting", this.selecting)
    if (this.hasToggleTarget) {
      this.toggleTarget.setAttribute("aria-pressed", String(this.selecting))
      this.toggleTarget.textContent = this.selecting ? "Done selecting" : "Select"
    }
    if (this.hasCountTarget) this.countTarget.textContent = `${ticked} selected`
    if (this.hasBarTarget) this.barTarget.hidden = !(this.selecting && ticked > 0)
  }
}
