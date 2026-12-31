import { Turbo } from "@hotwired/turbo-rails"

// The browser can keep a whole page that was left, and bring it back as it was,
// or load it again from its own files (the script in layouts/application hides
// that one). It is not shown until the server says that the person it is for is
// still the one signed in. Without that answer it stays hidden, with a notice
// and a way to ask again, so nothing typed in it is lost.
const LIMIT = 5000
const WHO = "cairn-signed-in"
const UNTOLD = "cairn_untold"

const root = document.documentElement
let title, titleOnScreen, drawingStored, asking, askWhenSeen, waiting, notice
let typedByAnother = root.dataset.withheld === "typed-by-another"

const withheld = () => "withheld" in root.dataset

// Whose page this entry of the browser's history was, for the script in the layout.
const sign = () => {
  const { signedIn } = document.body.dataset
  if (signedIn) history.replaceState({ ...history.state, signedIn }, "")
}
document.addEventListener("turbo:load", sign)
window.addEventListener("pagehide", sign)

// Hidden as it is left, so it cannot be seen for a moment when it comes back.
window.addEventListener("pagehide", (event) => {
  if (event.persisted && document.body.dataset.signedIn) root.dataset.withheld = ""
})

window.addEventListener("pageshow", (event) => {
  if (event.persisted && document.body.dataset.signedIn) ask()
})
if (withheld()) ask()

// The page takes no key meanwhile, and Escape does not close the notice. Tab goes
// round in it, as in any modal dialog, and it has one button. After a click
// beside that, the next key brings the focus back, and Enter or Space presses it.
window.addEventListener("keydown", (event) => {
  if (!withheld()) return
  const { key } = event
  const again = notice?.querySelector("button")
  const lost = again && document.activeElement !== again
  if (key === "Escape" || !notice?.contains(event.target)) event.stopImmediatePropagation()
  if (key === "Escape" || (again && key === "Tab") || (lost && [ "Enter", " " ].includes(key))) event.preventDefault()
  if (!lost || key === "Escape") return
  again.focus()
  if (key === "Enter" || key === " ") again.click()
}, true)

// Back and Forward within Cairn bring back Turbo's copy of a page. The page on
// screen stays until the server says yes; the other is only drawn hidden otherwise.
// Turbo waits meanwhile, also with what is asked for next, so it always goes on,
// at the latest at the limit.
document.addEventListener("turbo:before-cache", () => { document.body.dataset.stored = "" })
document.addEventListener("turbo:visit", () => { titleOnScreen = document.title })
document.addEventListener("turbo:before-render", async (event) => {
  const { newBody, resume } = event.detail
  if (!("stored" in newBody.dataset) || !newBody.dataset.signedIn) return
  event.preventDefault()
  // Turbo takes a scroll of the page on screen for one of the page to come.
  const { restorationData, restorationIdentifier } = Turbo.session.history
  const itsData = restorationData[restorationIdentifier]
  const itsTitle = document.title // Turbo has already put it in the head.
  document.title = titleOnScreen
  const status = await answerFor(newBody.dataset.signedIn, AbortSignal.timeout(LIMIT)).catch(() => null)
  document.title = itsTitle
  restorationData[restorationIdentifier] = itsData
  drawingStored = true
  if (status !== 204) root.dataset.withheld = "asked"
  if (withheld() && !askWhenSeen) document.addEventListener("turbo:render", () => settle(status), { once: true })
  resume()
})

// A page drawn while one is hidden is shown if it is the server's own answer.
document.addEventListener("turbo:render", () => {
  const stored = drawingStored
  drawingStored = false
  if (!withheld()) return
  title = document.title
  document.title = "Cairn"
  if (!stored && !typedByAnother && !askWhenSeen) show()
})

// The tabs of a browser are signed in together, so each tells the others for
// whom its page is. A tab with a page for someone else hides it at once, while
// it is behind, and asks when it is looked at. Not knowing counts as someone else.
document.addEventListener("turbo:load", () => {
  if (withheld()) return
  const { signedIn } = document.body.dataset
  if (signedIn || document.querySelector("form[action='/session']")) tell(signedIn ?? "")
})
window.addEventListener("storage", ({ key }) => { if (key === WHO) compare() })
document.addEventListener("visibilitychange", compare)

function tell(member) {
  try {
    if (localStorage.getItem(WHO) !== member) localStorage.setItem(WHO, member)
    if (localStorage.getItem(WHO) === member) return
  } catch {
    // Full, or not allowed.
  }
  // What the others would read is old, so until the browser is closed none reads it.
  document.cookie = `${UNTOLD}=1; path=/; SameSite=Lax${location.protocol === "https:" ? "; Secure" : ""}`
  try {
    localStorage.removeItem(WHO)
  } catch {
    // They have the cookie.
  }
}

function told(member) {
  try {
    return localStorage.getItem(WHO) === member && !document.cookie.split("; ").includes(`${UNTOLD}=1`)
  } catch {
    return false
  }
}

function compare() {
  const { signedIn } = document.body.dataset
  if (signedIn && !withheld() && !told(signedIn)) {
    withhold()
    askWhenSeen = true
  }
  if (askWhenSeen && document.visibilityState === "visible") ask()
}

window.addEventListener("online", () => { if (notice) ask() })

async function ask() {
  withhold()
  askWhenSeen = false
  asking?.abort()
  const { signal } = asking = new AbortController()
  const limit = setTimeout(() => asking.abort(), LIMIT)
  let status
  label("Checking…")
  try {
    status = await answerFor(document.body.dataset.signedIn, signal)
  } catch {
    // No connection, or no answer in time.
  }
  clearTimeout(limit)
  if (signal === asking.signal) settle(status)
}

function settle(status) {
  if (status === 204 && !typedByAnother) {
    show()
    tell(document.body.dataset.signedIn)
  } else if (status === 204 || status === 403) {
    typedByAnother = false
    document.addEventListener("turbo:render", show, { once: true })
    askForThePage()
  } else {
    offerToAsk()
  }
}

function offerToAsk() {
  notice ??= giveNotice()
  label("Try again")
}

// 204 for yes, 403 for no.
async function answerFor(member, signal) {
  return (await fetch(`/session?member=${member}`, { signal, cache: "no-store", redirect: "manual" })).status
}

function askForThePage() {
  delete document.body.dataset.signedIn // For no one, so nothing of it stays (signed_in.js).
  Turbo.cache.clear()
  Turbo.cache.exemptPageFromCache()
  Turbo.visit(Turbo.session.navigator.currentVisit?.location ?? location.href, { action: "replace" })
  clearTimeout(waiting)
  waiting = setTimeout(offerToAsk, LIMIT)
}

function label(text) {
  if (notice) notice.querySelector("button").textContent = text
}

function withhold() {
  root.dataset.withheld = "asked"
  title ??= document.title
  document.title = "Cairn"
}

function show() {
  delete root.dataset.withheld
  askWhenSeen = false
  clearTimeout(waiting)
  if (title) document.title = title
  title = null
  notice?.remove()
  notice = null
}

// Outside the body, which is hidden, and which a refresh may draw again.
function giveNotice() {
  const text = Object.assign(document.createElement("p"), { id: "kept-page-notice", className: "confirm-dialog__question", textContent: "Cairn could not check that you are still signed in." })
  const again = Object.assign(document.createElement("button"), { type: "button", className: "button" })
  const actions = Object.assign(document.createElement("div"), { className: "confirm-dialog__actions" })
  const dialog = Object.assign(document.createElement("dialog"), { className: "confirm-dialog" })
  dialog.setAttribute("aria-labelledby", text.id)
  again.addEventListener("click", ask)
  dialog.addEventListener("close", () => { if (withheld()) dialog.showModal() }) // As a phone's Back does
  actions.append(again)
  dialog.append(text, actions)
  root.append(dialog)
  dialog.showModal()
  return dialog
}
