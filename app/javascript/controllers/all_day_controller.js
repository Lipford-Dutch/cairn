import { Controller } from "@hotwired/stimulus"

// The All-day box on an event's form: ticked, the start and end become plain
// dates; unticked, dates and times again. What was typed is kept.
export default class extends Controller {
  static targets = [ "toggle", "field" ]

  connect() {
    this.switch()
  }

  switch() {
    const allDay = this.toggleTarget.checked
    this.fieldTargets.forEach((field) => {
      const value = field.value
      if (allDay && field.type !== "date") {
        field.dataset.time = value.slice(11, 16) || field.dataset.time || ""
        field.type = "date"
        field.value = value.slice(0, 10)
      } else if (!allDay && field.type !== "datetime-local") {
        field.type = "datetime-local"
        field.value = value ? `${value}T${field.dataset.time || "09:00"}` : ""
      }
    })
  }
}
