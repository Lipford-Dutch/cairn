import { Controller } from "@hotwired/stimulus"

// An event's time read in the reader's own zone, like every other time on the
// page. The server writes it in Cairn's zone with the zone named, which stays
// when there is no script. Marked data-local-time="off" so the local-time
// controller, which shows how long ago a moment was, leaves it alone.
// format: "time" (9:00 AM), "datetime" (Fri, Dec 25, 2026, 9:00 AM) or
// "range", with an end, for one sitting (Fri, Dec 25, 2026, 9:00 to 10:00 AM).
export default class extends Controller {
  static values = { format: { type: String, default: "datetime" }, end: String }

  connect() {
    const start = new Date(this.element.getAttribute("datetime"))
    if (Number.isNaN(start.getTime())) return

    const text = this.text(start)
    if (text) this.element.textContent = text
    this.element.title = full.format(start)
  }

  text(start) {
    if (this.formatValue === "time") return clock.format(start)
    if (this.formatValue === "range" && this.endValue) {
      const end = new Date(this.endValue)
      if (!Number.isNaN(end.getTime())) return full.formatRange(start, end)
    }
    return full.format(start)
  }
}

const clock = new Intl.DateTimeFormat(undefined, { hour: "numeric", minute: "2-digit" })
const full = new Intl.DateTimeFormat(undefined, {
  weekday: "short", year: "numeric", month: "short", day: "numeric", hour: "numeric", minute: "2-digit", timeZoneName: "short"
})
