import { Turbo, cable } from "@hotwired/turbo-rails"

// A page is for the person whose id is in its data-signed-in. Once they are
// signed out, or someone else is signed in, nothing of it stays or comes back.
const person = (body = document.body) => body.dataset.signedIn
let shownTo = person()

// A refresh draws its answer into the page on screen, and what is marked
// permanent, or is being typed, stays. An answer for someone else, or from
// another address, as to sign in, takes the place of the whole page instead.
document.addEventListener("turbo:before-render", (event) => {
  const { newBody, renderMethod } = event.detail
  const sentTo = Turbo.session.navigator.currentVisit?.redirectedToLocation
  if (renderMethod !== "morph" || (person(newBody) === person() && (!sentTo || sentTo.pathname === location.pathname))) return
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

// Back asks the server, not Turbo's copies of the last person's pages. Every
// page says for whom it is in its answer too, so they go before it is drawn,
// and the page being left is not kept.
document.addEventListener("turbo:before-fetch-response", ({ detail: { fetchResponse } }) => {
  if (!person() || !fetchResponse.succeeded || !fetchResponse.isHTML) return
  if (fetchResponse.header("X-Signed-In") === person()) return
  Turbo.cache.clear()
  Turbo.cache.exemptPageFromCache()
})

// The live connection, which is theirs, ends, and begins again for who is signed in.
document.addEventListener("turbo:load", async () => {
  const before = shownTo
  shownTo = person()
  if (!before || before === shownTo) return
  const consumer = await cable.getConsumer()
  consumer.disconnect()
  if (person()) consumer.connect()
})
