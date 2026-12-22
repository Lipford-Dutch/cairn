import { Controller } from "@hotwired/stimulus"

// Every <time datetime="…"> holding a moment (not a bare date) reads in the
// reader's own zone: "Just now", "5m ago", "Today 1:12am", "Yesterday 4:30pm",
// "Dec 8", or "Dec 8, 2025" for an earlier year, with the exact local date
// and time in its title. The server's absolute text is the fallback without
// script. Mark a <time> data-local-time="off" to keep it as it is. Times added
// later (Turbo Streams, frames) are picked up, and the words refresh each
// minute.
export default class extends Controller {
  connect() {
    this.render(this.element)
    this.observer = new MutationObserver((mutations) => {
      for (const mutation of mutations) {
        mutation.addedNodes.forEach((node) => { if (node.nodeType === Node.ELEMENT_NODE) this.render(node) })
      }
    })
    this.observer.observe(this.element, { childList: true, subtree: true })
    // A live refresh writes the server's words back into the times it keeps.
    this.onMorph = (event) => { if (event.target.tagName === "TIME") this.format(event.target) }
    this.element.addEventListener("turbo:morph-element", this.onMorph)
    this.timer = setInterval(() => this.render(this.element), 60_000)
  }

  disconnect() {
    this.observer?.disconnect()
    this.element.removeEventListener("turbo:morph-element", this.onMorph)
    clearInterval(this.timer)
  }

  render(root) {
    const times = root.matches?.("time[datetime]") ? [ root ] : root.querySelectorAll("time[datetime]")
    times.forEach((element) => this.format(element))
  }

  format(element) {
    if (element.dataset.localTime === "off" || element.closest("[contenteditable], lexxy-editor")) return
    const value = element.getAttribute("datetime")
    if (!value.includes("T")) return // a bare date ("2026-12-08") has no time of day to localise

    const date = new Date(value)
    if (Number.isNaN(date.getTime())) return

    if (!element.dataset.localTimeOriginal) element.dataset.localTimeOriginal = element.textContent
    const text = humanize(date, new Date())
    if (element.textContent !== text) element.textContent = text
    const exact = exactFormat.format(date)
    if (element.title !== exact) element.title = exact
  }
}

const exactFormat = new Intl.DateTimeFormat(undefined, { dateStyle: "full", timeStyle: "short" })
const MINUTE = 60_000
const HOUR = 60 * MINUTE

export function humanize(date, now) {
  const ago = now - date
  if (ago >= 0 && ago < MINUTE) return "Just now"
  if (ago >= 0 && ago < HOUR) return `${Math.floor(ago / MINUTE)}m ago`

  const days = dayDifference(date, now)
  if (days === 0) return `Today ${clock(date)}`
  if (days === 1) return `Yesterday ${clock(date)}`
  if (days === -1) return `Tomorrow ${clock(date)}`

  const month = date.toLocaleString("en-US", { month: "short" })
  const day = `${month} ${date.getDate()}`
  return date.getFullYear() === now.getFullYear() ? day : `${day}, ${date.getFullYear()}`
}

// Whole calendar days from date to now, in the reader's zone.
function dayDifference(date, now) {
  const start = new Date(date.getFullYear(), date.getMonth(), date.getDate())
  const end = new Date(now.getFullYear(), now.getMonth(), now.getDate())
  return Math.round((end - start) / (24 * HOUR))
}

// "1:12am", "4:30pm".
function clock(date) {
  const hours = date.getHours()
  const minutes = String(date.getMinutes()).padStart(2, "0")
  return `${hours % 12 || 12}:${minutes}${hours < 12 ? "am" : "pm"}`
}
