// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import { Turbo } from "@hotwired/turbo-rails"
import "confirm"
import "controllers"

// The live refresh this page's own save caused. Turbo skips it, but only
// after its debounce, which keeps the last refresh of several close together:
// one asked for just before (by the card drawer, or by what someone else
// changed) was dropped with it. So it is taken out before it gets there.
document.addEventListener("turbo:before-stream-render", (event) => {
  const stream = event.detail.newStream
  if (stream.action === "refresh" && Turbo.session.recentRequests.has(stream.requestId)) event.preventDefault()
})

// Turbo 8.0.23 (turbo-rails 2.0.23) records scroll position only via the
// asynchronous `scroll` event (ScrollObserver#onScroll ->
// Session#scrollPositionChanged -> History#updateRestorationData).
// Two orders of events lose the saved scroll position:
// 1. On Back (popstate -> turbo:visit restore -> turbo:render):
//    `history.restorationIdentifier` already points to the target entry while
//    the departing page is still in the DOM. When the departing page's late
//    `scroll` event arrives before turbo:render, scrollPositionChanged
//    overwrites the target entry's saved position with 0:
//    - Passing: scrollTo 0 0 -> scrollevent -> turbo:visit restore -> scrollTo 0 100
//    - Failing: scrollTo 0 0 -> turbo:visit restore -> scrollevent -> scrollTo 0 0
// 2. After a page refresh (morph), Turbo assigns a new restorationIdentifier
//    with no saved scrollPosition; leaving without scrolling again (or leaving
//    before a scroll event fires) leaves the entry with no position.
const turboHistory = Turbo.session.history
if (typeof Turbo.session.scrollPositionChanged !== "function" ||
    typeof turboHistory?.updateRestorationData !== "function" ||
    typeof turboHistory?.restorationData !== "object" ||
    typeof Turbo.session.navigator?.proposeVisit !== "function") {
  throw new Error("Turbo scroll history API changed; update scroll restoration guard in application.js")
}

let restoringScroll = false
let displayedEntryId = turboHistory.restorationIdentifier
document.addEventListener("turbo:visit", ({ detail: { action } }) => {
  if (action === "restore") {
    if (!restoringScroll && displayedEntryId && displayedEntryId !== turboHistory.restorationIdentifier) {
      turboHistory.restorationData[displayedEntryId] = {
        ...turboHistory.restorationData[displayedEntryId],
        scrollPosition: { x: window.scrollX, y: window.scrollY }
      }
    }
    restoringScroll = true
  } else {
    restoringScroll = false
    turboHistory.updateRestorationData({ scrollPosition: { x: window.scrollX, y: window.scrollY } })
  }
})
document.addEventListener("turbo:render", () => {
  restoringScroll = false
  displayedEntryId = turboHistory.restorationIdentifier
})
document.addEventListener("turbo:load", () => {
  restoringScroll = false
  displayedEntryId = turboHistory.restorationIdentifier
})
document.addEventListener("turbo:fetch-request-error", () => { restoringScroll = false })

const recordScrollPosition = Turbo.session.scrollPositionChanged.bind(Turbo.session)
Turbo.session.scrollPositionChanged = (position) => {
  if (restoringScroll && Turbo.session.navigator.currentVisit?.action === "restore") return
  restoringScroll = false
  recordScrollPosition(position)
}
document.addEventListener("turbo:morph", () => {
  displayedEntryId = turboHistory.restorationIdentifier
  turboHistory.updateRestorationData({ scrollPosition: { x: window.scrollX, y: window.scrollY } })
})

// The formatted-text editor. Mentions are application/vnd.cairn.mention
// attachments, and an image is only ever a stored file, never a remote URL.
import { configure } from "lexxy"
configure({
  global: { attachmentContentTypeNamespace: "cairn" },
  default: { remoteImages: false }
})
