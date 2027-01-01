import { Turbo } from "@hotwired/turbo-rails"
import { disconnectLive, syncLive } from "signed_in"

// The browser can keep a whole page that was left, and bring it back as it was,
// or load it again from its own files (the script in layouts/application hides
// that one). It is not shown until the server says that the person it is for is
// still the one signed in. Without that answer it stays hidden, with a notice
// and a way to ask again, so nothing typed in it is lost.
const LIMIT = 5000
const WHO = "cairn-signed-in"
const UNTOLD = "cairn_untold"

const root = document.documentElement
const channel = (() => {
  try {
    return typeof BroadcastChannel === "function" ? new BroadcastChannel(WHO) : null
  } catch {
    return null
  }
})()

const visitEpochs = new WeakMap()
const guardedVisits = new WeakSet()
const formSubmissionEpochs = new WeakMap()
const frameRequestEpochs = new WeakMap()

let epoch = 0
let minFreshEpoch = 0
let knownMember
let hiddenSinceQuietCheck = false
let blurredSinceQuietCheck = false
let title, titleOnScreen, drawingStored, activeCheck, askWhenSeen, waiting, notice
let expectedReplacementVisit = null
let pendingStoredOutcome = null
let pendingRender = null
let typedByAnother = root.dataset.withheld === "typed-by-another"

const withheld = () => "withheld" in root.dataset

// Whose page this entry of the browser's history was, for the script in the layout.
const sign = () => {
  const { signedIn } = document.body.dataset
  if (signedIn && !withheld()) history.replaceState({ ...history.state, signedIn }, "")
}
document.addEventListener("turbo:load", sign)
window.addEventListener("pagehide", sign)

// Hidden as it is left, so it cannot be seen for a moment when it comes back.
window.addEventListener("pagehide", (event) => {
  if (!event.persisted || !document.body.dataset.signedIn) return
  invalidateEpoch()
  root.dataset.withheld = ""
})

window.addEventListener("pageshow", (event) => {
  if (event.persisted && document.body.dataset.signedIn) ask()
})
if (withheld()) ask()

document.addEventListener("cairn:replace-page", (event) => {
  event.preventDefault()
  withhold()
  askForThePage(event.detail?.url)
})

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

// No writes from a hidden body while withheld.
document.addEventListener("submit", (event) => {
  if (!withheld()) return
  event.preventDefault()
  event.stopImmediatePropagation()
}, true)

document.addEventListener("turbo:submit-start", (event) => {
  const submission = event.detail?.formSubmission
  if (!submission) return
  if (withheld()) {
    submission.stop()
    return
  }
  formSubmissionEpochs.set(submission, epoch)
})

// Record each visit, form, or frame request's starting epoch explicitly without
// pausing requests via preventDefault().
document.addEventListener("turbo:before-fetch-request", (event) => {
  if (event.target === document.documentElement) {
    const visit = Turbo.session.navigator.currentVisit
    if (visit) trackVisit(visit)
  } else if (event.target instanceof Element && event.target.tagName === "FORM") {
    const submission = Turbo.session.navigator.formSubmission
    if (submission && !formSubmissionEpochs.has(submission)) formSubmissionEpochs.set(submission, epoch)
  } else if (event.target instanceof Element && event.target.tagName === "TURBO-FRAME") {
    frameRequestEpochs.set(event.target, epoch)
  }
}, true)

// Drop obsolete frame or form responses started before minFreshEpoch so stale
// frames/forms cannot render over a replaced page, while allowing legitimate
// new frames connecting on the replacement body (epoch >= minFreshEpoch).
document.addEventListener("turbo:before-fetch-response", (event) => {
  if (event.target instanceof Element && event.target.tagName === "TURBO-FRAME") {
    const startEpoch = frameRequestEpochs.get(event.target)
    if (startEpoch !== undefined && startEpoch < minFreshEpoch) {
      event.preventDefault()
      event.stopImmediatePropagation()
    }
    return
  }
  if (withheld()) return
  if (event.target instanceof Element && event.target.tagName === "FORM") {
    const startEpoch = formSubmissionEpochs.get(Turbo.session.navigator.formSubmission)
    if (startEpoch !== undefined && startEpoch < minFreshEpoch) {
      event.preventDefault()
      event.stopImmediatePropagation()
    }
  }
}, true)

function finishDroppedVisit(visit) {
  visit.cancel()
  if (Turbo.session.navigator.currentVisit === visit) delete Turbo.session.navigator.currentVisit
  Turbo.session.view.unmarkVisitDirection()
  document.documentElement.removeAttribute("aria-busy")
  Turbo.session.adapter.hideVisitProgressBar()
}

function guardVisit(visit) {
  if (guardedVisits.has(visit)) return
  guardedVisits.add(visit)
  const recordResponse = visit.recordResponse.bind(visit)
  visit.recordResponse = (...args) => {
    if (visit.state === "canceled" || visit !== Turbo.session.navigator.currentVisit) return
    if (!withheld() && (visitEpochs.get(visit) ?? 0) < minFreshEpoch) {
      finishDroppedVisit(visit)
      return
    }
    return recordResponse(...args)
  }
}

function trackVisit(visit) {
  if (!visitEpochs.has(visit)) {
    const startedAt = visit.hasPreloadedResponse?.()
      ? (formSubmissionEpochs.get(Turbo.session.navigator.formSubmission) ?? epoch)
      : epoch
    visitEpochs.set(visit, startedAt)
  }
  guardVisit(visit)
}

// Back and Forward within Cairn bring back Turbo's copy of a page. The page on
// screen stays until the server says yes; the other is only drawn hidden otherwise.
// Turbo waits meanwhile, also with what is asked for next, so it always goes on,
// at the latest at the limit.
document.addEventListener("turbo:before-cache", () => { document.body.dataset.stored = "" })
document.addEventListener("turbo:visit", () => {
  titleOnScreen = document.title
  const visit = Turbo.session.navigator.currentVisit
  if (visit) trackVisit(visit)
  if (activeCheck?.stored) invalidateEpoch()
})

document.addEventListener("turbo:before-render", async (event) => {
  const { newBody, resume } = event.detail
  const visit = Turbo.session.navigator.currentVisit
  if (!("stored" in newBody.dataset) || !newBody.dataset.signedIn) {
    const requestEpoch = visit
      ? visitEpochs.get(visit)
      : formSubmissionEpochs.get(Turbo.session.navigator.formSubmission)
    pendingRender = { visit, requestEpoch }
    if (!withheld() && requestEpoch !== undefined && requestEpoch < minFreshEpoch) {
      withhold(false)
      askWhenSeen = document.visibilityState !== "visible"
    }
    return
  }

  event.preventDefault()
  // Turbo takes a scroll of the page on screen for one of the page to come.
  const { restorationData, restorationIdentifier } = Turbo.session.history
  const itsData = restorationData[restorationIdentifier]
  const itsTitle = document.title // Turbo has already put it in the head.
  document.title = titleOnScreen

  const { check, promise } = startCheck({ member: newBody.dataset.signedIn, body: newBody, stored: true })
  const status = await promise

  restorationData[restorationIdentifier] = itsData

  const stillCurrent = check.id === epoch &&
    !check.superseded &&
    document.visibilityState === "visible" &&
    (!visit || visit === Turbo.session.navigator.currentVisit)
  const accepted = stillCurrent && !check.timedOut && status === 204 && !typedByAnother

  drawingStored = newBody
  pendingRender = null
  pendingStoredOutcome = null

  if (accepted) {
    if (!withheld()) document.title = itsTitle
    pendingStoredOutcome = { check, accepted: true, title: itsTitle }
  } else {
    withhold(false)
    document.title = "Cairn"
    if (stillCurrent && !askWhenSeen) {
      pendingStoredOutcome = { check, status, title: itsTitle }
    } else if (!askWhenSeen && document.visibilityState === "visible" && (!visit || visit === Turbo.session.navigator.currentVisit)) {
      pendingStoredOutcome = { check, reask: true, title: itsTitle }
    }
  }
  resume()
})

// A page drawn while one is hidden is shown only if it is a fresh server answer
// for the current epoch, or an accepted stored render.
document.addEventListener("turbo:render", () => {
  const stored = drawingStored === document.body
  drawingStored = null

  const storedOutcome = pendingStoredOutcome
  pendingStoredOutcome = null

  const render = pendingRender
  pendingRender = null

  if (stored) {
    if (storedOutcome?.accepted && storedOutcome.check.body === document.body) {
      const stillValid = storedOutcome.check.id === epoch &&
        !storedOutcome.check.superseded &&
        document.visibilityState === "visible"
      if (stillValid) {
        if (withheld()) {
          title = storedOutcome.title
          show()
        }
        return
      }
      withhold(false)
      if (document.visibilityState === "visible") ask()
      else askWhenSeen = true
      return
    }
    if (withheld()) {
      if (storedOutcome?.check.body === document.body && storedOutcome.title) {
        title = storedOutcome.title
      } else if (document.title !== "Cairn") {
        title = document.title
      }
      document.title = "Cairn"
    }
    if (storedOutcome?.check.body === document.body) {
      if (storedOutcome.reask) {
        ask()
      } else {
        settle(storedOutcome.status, storedOutcome.check)
      }
    }
    return
  }

  if (!withheld()) return
  title = document.title
  document.title = "Cairn"

  const fresh = Boolean(render) &&
    render.visit === Turbo.session.navigator.currentVisit &&
    render.requestEpoch !== undefined &&
    render.requestEpoch >= minFreshEpoch
  const signedOut = !document.body.dataset.signedIn
  const replacementMatched = expectedReplacementVisit && render?.visit === expectedReplacementVisit
  const allowed = fresh &&
    !askWhenSeen &&
    document.visibilityState === "visible" &&
    (!activeCheck || signedOut) &&
    (!typedByAnother || replacementMatched || signedOut)

  if (allowed) {
    expectedReplacementVisit = null
    typedByAnother = false
    show()
  } else if (!activeCheck && !notice && !askWhenSeen && !expectedReplacementVisit && document.visibilityState === "visible") {
    if (document.body.dataset.signedIn) ask()
    else askForThePage()
  }
})

// The tabs of a browser are signed in together, so each tells the others for
// whom its page is. A tab with a page for someone else hides it at once, while
// it is behind, and asks when it is looked at. Not knowing counts as someone else.
document.addEventListener("turbo:load", () => {
  if (withheld()) return
  const { signedIn } = document.body.dataset
  if (signedIn || document.querySelector("form[action='/session']")) tell(signedIn ?? "")
})

if (channel) {
  channel.addEventListener("message", ({ data }) => {
    if (typeof data?.member === "string") noteOtherMember(data.member)
  })
}

window.addEventListener("storage", ({ key, newValue }) => {
  if (key !== null && key !== WHO) return
  noteOtherMember(newValue ?? "")
})

document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "hidden") {
    hiddenSinceQuietCheck = true
    if (activeCheck && !activeCheck.quiet) {
      invalidateEpoch()
      withhold(false)
      askWhenSeen = true
    } else if (activeCheck?.quiet) {
      cancelActiveCheck()
    } else if (withheld() && !notice) {
      askWhenSeen = true
    }
    return
  }
  const returned = hiddenSinceQuietCheck
  hiddenSinceQuietCheck = false
  blurredSinceQuietCheck = false
  compare({ quietIfUnchanged: returned })
})

window.addEventListener("blur", () => { blurredSinceQuietCheck = true })

window.addEventListener("focus", () => {
  const shouldQuietCheck = blurredSinceQuietCheck
  blurredSinceQuietCheck = false
  compare({ quietIfUnchanged: shouldQuietCheck })
})

window.addEventListener("online", () => {
  if (notice) {
    ask()
  } else if (!withheld() && document.visibilityState === "visible" && !activeCheck && document.body.dataset.signedIn) {
    askQuietly()
  }
})

function tell(member) {
  let stored = false
  try {
    if (localStorage.getItem(WHO) !== member) localStorage.setItem(WHO, member)
    stored = localStorage.getItem(WHO) === member
  } catch {
    // Full, or not allowed.
  }
  if (!stored) {
    // What the others would read is old, so until the browser is closed none reads it.
    document.cookie = `${UNTOLD}=1; path=/; SameSite=Lax${location.protocol === "https:" ? "; Secure" : ""}`
    try {
      localStorage.removeItem(WHO)
    } catch {
      // They have the cookie.
    }
  }
  if (member !== knownMember) {
    knownMember = member
    try {
      channel?.postMessage({ member })
    } catch {
      // BroadcastChannel unavailable or closed.
    }
  }
}

function told(member) {
  try {
    return localStorage.getItem(WHO) === member && !document.cookie.split("; ").includes(`${UNTOLD}=1`)
  } catch {
    return false
  }
}

function noteOtherMember(member) {
  const { signedIn } = document.body.dataset
  if (!signedIn && !withheld()) {
    knownMember = member
    return
  }
  if (signedIn && member === signedIn) {
    knownMember = member
    return
  }
  if (withheld() && knownMember === member && (activeCheck || askWhenSeen || expectedReplacementVisit)) return
  knownMember = member
  invalidateEpoch()
  expectedReplacementVisit = null
  withhold(false)
  if (document.visibilityState === "visible") {
    if (signedIn) ask()
    else askForThePage()
  } else {
    askWhenSeen = true
  }
}

function compare({ quietIfUnchanged = false } = {}) {
  const { signedIn } = document.body.dataset
  if (!signedIn && !withheld()) return
  const visible = document.visibilityState === "visible"
  if (signedIn && !told(signedIn)) {
    if (!withheld()) {
      withhold()
      askWhenSeen = true
    } else if (!activeCheck && !notice) {
      askWhenSeen = true
    }
  }
  if (askWhenSeen && visible) {
    if (signedIn) ask()
    else askForThePage()
  } else if (quietIfUnchanged && signedIn && !withheld() && visible && !activeCheck) {
    askQuietly()
  }
}

function invalidateEpoch() {
  epoch += 1
  minFreshEpoch = epoch
  cancelActiveCheck()
}

function cancelActiveCheck() {
  if (!activeCheck) return
  activeCheck.superseded = true
  activeCheck.controller.abort()
  activeCheck = null
}

function startCheck({ member, body, quiet = false, stored = false }) {
  cancelActiveCheck()
  const id = ++epoch
  const controller = new AbortController()
  const check = { id, controller, member, body, quiet, stored, timedOut: false, superseded: false }
  activeCheck = check
  const limit = setTimeout(() => {
    check.timedOut = true
    controller.abort()
  }, LIMIT)
  const promise = answerFor(member, controller.signal)
    .catch(() => null)
    .finally(() => {
      clearTimeout(limit)
      if (activeCheck === check) activeCheck = null
    })
  return { check, promise }
}

async function ask() {
  const member = document.body.dataset.signedIn ?? ""
  if (!member && !withheld()) return
  withhold(false)
  askWhenSeen = false
  const { check, promise } = startCheck({ member, body: document.body })
  minFreshEpoch = Math.max(minFreshEpoch, check.id)
  label("Checking…")
  const status = await promise
  settle(status, check)
}

async function askQuietly() {
  const member = document.body.dataset.signedIn
  if (!member || withheld() || activeCheck) return
  const { check, promise } = startCheck({ member, body: document.body, quiet: true })
  const status = await promise
  if (check.id !== epoch || check.superseded || check.timedOut) return
  if (document.body !== check.body || document.body.dataset.signedIn !== check.member) return
  if (status === 403) {
    withhold()
    askForThePage()
  }
}

function settle(status, check) {
  if (check.id !== epoch || check.superseded) return
  if (document.body !== check.body || (document.body.dataset.signedIn ?? "") !== check.member) {
    if (withheld() && !activeCheck) {
      if (document.visibilityState === "visible") {
        if (document.body.dataset.signedIn) ask()
        else askForThePage()
      } else {
        askWhenSeen = true
      }
    }
    return
  }
  if (!check.timedOut && status === 204 && check.member && !typedByAnother) {
    if (document.visibilityState !== "visible") {
      askWhenSeen = true
      return
    }
    show()
    sign()
    tell(check.member)
  } else if (!check.timedOut && (status === 204 || status === 403)) {
    if (document.visibilityState !== "visible") {
      disconnectLive()
      askWhenSeen = true
      return
    }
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

function askForThePage(url) {
  invalidateEpoch()
  askWhenSeen = false
  delete document.body.dataset.signedIn // For no one, so nothing of it stays (signed_in.js).
  Turbo.cache.clear()
  Turbo.cache.exemptPageFromCache()
  disconnectLive()
  Turbo.visit(url ?? Turbo.session.navigator.currentVisit?.location ?? location.href, { action: "replace" })
  expectedReplacementVisit = Turbo.session.navigator.currentVisit
  clearTimeout(waiting)
  waiting = setTimeout(offerToAsk, LIMIT)
}

function label(text) {
  if (notice) notice.querySelector("button").textContent = text
}

function withhold(bumpEpoch = true) {
  if (bumpEpoch) epoch += 1
  minFreshEpoch = Math.max(minFreshEpoch, epoch)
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
  syncLive()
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
