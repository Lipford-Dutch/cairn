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
// 1. On Back (popstate -> turbo:visit restore -> turbo:load):
//    `history.restorationIdentifier` already points to the target entry while
//    the departing page is still in the DOM. When the departing page's late
//    `scroll` event arrives before turbo:load, scrollPositionChanged overwrites
//    the target entry's saved position with 0:
//    - Passing: scrollTo 0 0 -> scrollevent -> turbo:visit restore -> scrollTo 0 100
//    - Failing: scrollTo 0 0 -> turbo:visit restore -> scrollevent -> scrollTo 0 0
// 2. After a page refresh (morph), Turbo assigns a new restorationIdentifier
//    with no saved scrollPosition; leaving without scrolling again (or leaving
//    before a scroll event fires) leaves the entry with no position.
// If a future Turbo version changes these internals, fall back to Turbo's own
// behavior rather than breaking navigation; system tests assert these APIs.
const turboHistory = Turbo.session.history
const turboNavigator = Turbo.session.navigator
if (typeof Turbo.session.scrollPositionChanged === "function" &&
    typeof turboHistory?.updateRestorationData === "function" &&
    typeof turboHistory?.restorationData === "object" &&
    typeof turboHistory?.restorationIdentifier === "string" &&
    typeof turboNavigator?.proposeVisit === "function") {
  let restoringScroll = false
  let displayedEntryId = turboHistory.restorationIdentifier

  const saveDisplayedScroll = () => {
    if (!displayedEntryId) return
    turboHistory.restorationData[displayedEntryId] = {
      ...turboHistory.restorationData[displayedEntryId],
      scrollPosition: { x: window.scrollX, y: window.scrollY }
    }
  }

  document.addEventListener("turbo:visit", ({ detail: { action } }) => {
    const visit = turboNavigator.currentVisit
    if (!visit || typeof visit.state !== "string" || typeof visit.action !== "string") {
      restoringScroll = false
      return
    }
    if (!restoringScroll) saveDisplayedScroll()
    restoringScroll = action === "restore"
  })
  document.addEventListener("turbo:render", () => {
    displayedEntryId = turboHistory.restorationIdentifier
  })
  document.addEventListener("turbo:load", () => {
    restoringScroll = false
    displayedEntryId = turboHistory.restorationIdentifier
  })

  const recordScrollPosition = Turbo.session.scrollPositionChanged.bind(Turbo.session)
  Turbo.session.scrollPositionChanged = (position) => {
    const visit = turboNavigator.currentVisit
    if (visit?.state === "started" &&
        ((restoringScroll && visit.action === "restore") ||
         (displayedEntryId && displayedEntryId !== turboHistory.restorationIdentifier))) return
    restoringScroll = false
    recordScrollPosition(position)
  }
}

// The formatted-text editor. Mentions are application/vnd.cairn.mention
// attachments, and an image is only ever a stored file, never a remote URL.
import { configure } from "lexxy"
configure({
  global: { attachmentContentTypeNamespace: "cairn" },
  default: { remoteImages: false }
})
