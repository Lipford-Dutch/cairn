import { Controller } from "@hotwired/stimulus"

// Toggles "Everyone" / "No one" on the message notify picker and updates the
// live count of how many people will be told when published.
export default class extends Controller {
  static targets = [ "checkbox", "count" ]

  connect() {
    this.update()
  }

  all() {
    this.checkboxTargets.forEach((box) => { box.checked = true })
    this.update()
  }

  none() {
    this.checkboxTargets.forEach((box) => { box.checked = false })
    this.update()
  }

  update() {
    const selected = this.checkboxTargets.filter((box) => box.checked).length
    if (selected === 0) {
      this.countTarget.textContent = "No one will be told"
    } else if (selected === 1) {
      this.countTarget.textContent = "1 person will be told"
    } else {
      this.countTarget.textContent = `${selected} people will be told`
    }
  }
}
