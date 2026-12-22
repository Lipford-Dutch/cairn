import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

const COOKIE = "cairn_time_zone"
const YEAR = 365 * 24 * 60 * 60

// Tells the server the reader's time zone in a cookie, so the calendar puts an
// event on its day there. A calendar laid out for another zone (the first
// visit, or after travelling) is fetched again once; without cookies it stays
// in Cairn's zone.
export default class extends Controller {
  static targets = [ "laidOut" ]

  initialize() {
    this.zone = Intl.DateTimeFormat().resolvedOptions().timeZone || ""
    this.value = encodeURIComponent(this.zone)
    if (this.zone && !this.kept) {
      const secure = window.location.protocol === "https:" ? "; secure" : ""
      document.cookie = `${COOKIE}=${this.value}; path=/; max-age=${YEAR}; samesite=lax${secure}`
    }
  }

  laidOutTargetConnected(element) {
    if (this.asked || element.dataset.timeZoneUsed === this.zone || !this.kept) return
    if (document.documentElement.hasAttribute("data-turbo-preview")) return

    this.asked = true
    Turbo.visit(window.location.href, { action: "replace" })
  }

  get kept() {
    return this.value !== "" && document.cookie.split("; ").includes(`${COOKIE}=${this.value}`)
  }
}
