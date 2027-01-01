import { Turbo, cable } from "@hotwired/turbo-rails"

// A page is for the person whose id is in its data-signed-in. Once they are
// signed out, or someone else is signed in, nothing of it stays or comes back.
const person = (body = document.body) => body.dataset.signedIn
const withheld = () => "withheld" in document.documentElement.dataset
let shownTo = person()
let cableDisconnected = false

export function rawResponseMemberMismatch(response) {
  const current = person()
  if (!current || !response?.headers?.get("Content-Type")?.includes("text/html")) return false
  const responseMember = response.headers.get("X-Signed-In")
  return (Boolean(responseMember) && responseMember !== current) ||
    (response.ok && responseMember !== current)
}

export async function disconnectLive() {
  cableDisconnected = true
  const consumer = await cable.getConsumer()
  consumer.disconnect()
}

export async function syncLive() {
  if (withheld()) return
  const before = shownTo
  shownTo = person()
  const changed = Boolean(before && before !== shownTo)
  if (!changed && !(cableDisconnected && shownTo)) return
  cableDisconnected = false
  const consumer = await cable.getConsumer()
  if (changed) consumer.disconnect()
  if (shownTo) consumer.connect()
}

export function replacePageForMemberChange(url = location.href) {
  const event = new CustomEvent("cairn:replace-page", { detail: { url }, cancelable: true })
  if (!document.dispatchEvent(event)) return
  document.documentElement.dataset.withheld = "asked"
  delete document.body.dataset.signedIn
  Turbo.cache.clear()
  Turbo.cache.exemptPageFromCache()
  disconnectLive()
  Turbo.visit(url, { action: "replace" })
}

function fetchResponseMemberMismatch(fetchResponse) {
  const current = person()
  if (!current || !fetchResponse?.isHTML) return false
  const responseMember = fetchResponse.header("X-Signed-In")
  return (Boolean(responseMember) && responseMember !== current) ||
    (fetchResponse.succeeded && responseMember !== current)
}

function frameFor(target) {
  if (!(target instanceof Element)) return null
  if (target.tagName === "TURBO-FRAME") return target
  if (target.tagName !== "FORM") return null
  const frameId = target.getAttribute("data-turbo-frame")
  if (frameId === "_top") return null
  return frameId ? document.getElementById(frameId) : target.closest("turbo-frame")
}

// A refresh draws its answer into the page on screen, and what is marked
// permanent, or is being typed, stays. An answer for someone else, or from
// another address, as to sign in, takes the place of the whole page instead,
// stripping permanent markers from the outgoing body before Bardo maps them.
document.addEventListener("turbo:before-render", (event) => {
  const { newBody, renderMethod } = event.detail
  const sentTo = Turbo.session.navigator.currentVisit?.redirectedToLocation
  const sameMember = person(newBody) === person() && (!shownTo || person(newBody) === shownTo)
  const redirectedMorph = renderMethod === "morph" && sentTo && sentTo.pathname !== location.pathname
  if (sameMember && !redirectedMorph) return
  for (const permanent of document.body.querySelectorAll("[data-turbo-permanent]")) {
    permanent.removeAttribute("data-turbo-permanent")
  }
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
// and the page being left is not kept. A frame answer for someone else never
// lands inside this person's page; the whole page is replaced instead.
document.addEventListener("turbo:before-fetch-response", (event) => {
  const { fetchResponse } = event.detail
  if (!fetchResponseMemberMismatch(fetchResponse)) return
  Turbo.cache.clear()
  Turbo.cache.exemptPageFromCache()
  if (!frameFor(event.target)) return
  event.preventDefault()
  event.stopImmediatePropagation()
  replacePageForMemberChange(fetchResponse.redirected ? fetchResponse.location.href : location.href)
}, true)

// The live connection, which is theirs, ends, and begins again for who is signed in.
document.addEventListener("turbo:load", syncLive)
