import { Turbo } from "@hotwired/turbo-rails"

// A refresh draws its answer into the page on screen, and what is marked
// permanent, or is being typed, stays. An answer from another address, as to
// sign in, takes the place of the whole page instead.
document.addEventListener("turbo:before-render", (event) => {
  const { renderMethod } = event.detail
  const sentTo = Turbo.session.navigator.currentVisit?.redirectedToLocation
  if (renderMethod !== "morph" || !sentTo || sentTo.pathname === location.pathname) return
  event.detail.render = (page, next) => {
    page.replaceWith(next)
    next.querySelector("[autofocus]")?.focus()
  }
})

// The same for a frame: another page that has no such frame is opened. It is
// asked for again, since a frame's answer comes without the page's own head.
document.addEventListener("turbo:frame-missing", (event) => {
  const { response, visit } = event.detail
  if (event.defaultPrevented || !response.redirected) return
  event.preventDefault()
  visit(response.url)
})
