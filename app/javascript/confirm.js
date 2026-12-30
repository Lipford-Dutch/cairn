import { Turbo } from "@hotwired/turbo-rails"

// Asks before a form that carries data-turbo-confirm is sent, in Cairn's own
// <dialog>: the browser's own question shows nothing and answers "no" in the desktop
// app's window on macOS. The form is held here, before Turbo sees it, so one
// Turbo leaves alone (data-turbo="false") asks as well, and a live refresh
// that arrives in the meantime does not cancel what is being asked about.
//
// Only a press on the button that says yes is a yes. Cancel, which has the
// focus, Escape, a click outside, leaving the page, and a page that changed
// what was asked about are all a no.
//
// Each press does one thing. The second click of a double click lands where
// the dialog has just opened, or on the page behind it, where it has just
// closed. So the dialog takes no yes, and then the page no press, for this many
// milliseconds.
const SETTLE = 500

let answerNow = null // answers the question on the screen, if there is one
let approved = null // the form being sent after a yes

function questionOf(form, submitter) {
  return submitter?.getAttribute("data-turbo-confirm") ?? form.getAttribute("data-turbo-confirm")
}

// Everything the person is asked about: where the form goes, with what. The
// token that protects the form is made anew by each refresh and says nothing.
function snapshot(form, submitter) {
  const data = new FormData(form)
  data.delete("authenticity_token")
  const attributes = [ form, submitter ].map((element) =>
    [ "action", "method", "formaction", "formmethod", "name", "value", "data-turbo-confirm" ].map((name) => element?.getAttribute(name)))
  return JSON.stringify([ attributes, [ ...data ].map(([ name, value ]) => [ name, value.name ?? value ]) ])
}

function button(text, className) {
  return Object.assign(document.createElement("button"), { type: "button", className, textContent: text })
}

// Resolves to whether the person said yes. `unchanged` says whether what they
// are asked about is still there and the same.
function ask(question, asker, unchanged) {
  if (answerNow) return Promise.resolve(false)

  const label = asker?.textContent.trim() || asker?.value || "OK"
  const danger = asker?.matches(".button--danger, .menu__item--danger")
  const text = Object.assign(document.createElement("p"), { id: "confirm-dialog-question", className: "confirm-dialog__question", textContent: question })
  const cancel = button("Cancel", "button button--secondary")
  const yes = button(label, danger ? "button button--secondary button--danger" : "button")
  const actions = Object.assign(document.createElement("div"), { className: "confirm-dialog__actions" })
  const dialog = Object.assign(document.createElement("dialog"), { id: "confirm-dialog", className: "confirm-dialog" })
  dialog.setAttribute("aria-labelledby", text.id)
  cancel.autofocus = true
  yes.disabled = true
  yes.dataset.confirmYes = ""
  actions.append(cancel, yes)
  dialog.append(text, actions)
  document.body.append(dialog)

  return new Promise((resolve) => {
    const opened = performance.now()
    const listeners = new AbortController()
    const { signal } = listeners
    const changed = new MutationObserver(() => { if (!unchanged()) answer(false) })
    const settled = setTimeout(() => { yes.disabled = false }, SETTLE)

    const answer = (value, { pressed = true } = {}) => {
      if (signal.aborted) return
      value &&= unchanged()
      listeners.abort()
      changed.disconnect()
      clearTimeout(settled)
      answerNow = null
      if (pressed) shield.up()
      dialog.close()
      dialog.remove()
      // Safari does not focus a button that is clicked, so it cannot give the
      // focus back by itself.
      if (asker?.isConnected) asker.focus({ preventScroll: true })
      resolve(value)
    }
    answerNow = answer

    // By when it was pressed: a busy page can hear of it later.
    const tooSoon = (event) => event.detail > 1 || (event.detail > 0 && event.timeStamp - opened < SETTLE)
    const outside = (event) => {
      const box = dialog.getBoundingClientRect()
      return event.clientX < box.left || event.clientX > box.right || event.clientY < box.top || event.clientY > box.bottom
    }
    let pressedOutside = false

    yes.addEventListener("click", (event) => { if (!tooSoon(event)) answer(true) }, { signal })
    cancel.addEventListener("click", (event) => { if (!tooSoon(event)) answer(false) }, { signal })
    // Pressed and let go outside: text selected in the question can end there.
    dialog.addEventListener("pointerdown", (event) => { pressedOutside = outside(event) }, { signal })
    dialog.addEventListener("click", (event) => {
      if (event.target === dialog && pressedOutside && outside(event) && !tooSoon(event)) answer(false)
    }, { signal })
    // Escape presses nothing on the page.
    dialog.addEventListener("cancel", (event) => { event.preventDefault(); answer(false, { pressed: false }) }, { signal })
    dialog.addEventListener("close", () => answer(false), { signal })
    // An Enter still held down from the button that asked is no answer.
    dialog.addEventListener("keydown", (event) => { if (event.key === "Enter" && event.repeat) event.preventDefault() }, { signal })
    // Before Turbo keeps a copy of the page, with the question in it.
    document.addEventListener("turbo:before-cache", () => answer(false), { signal })
    window.addEventListener("popstate", () => answer(false), { signal })
    window.addEventListener("pagehide", () => answer(false), { signal })
    changed.observe(document.documentElement, { childList: true, subtree: true, attributes: true })

    dialog.showModal()
  })
}

function askFor(form, submitter, question) {
  const before = snapshot(form, submitter)
  return ask(question, submitter, () =>
    form.isConnected && (!submitter || submitter.form === form) && snapshot(form, submitter) === before)
}

// Between the page and what is left of the press that closed the question: the
// rest of a double click or tap, and a key still held down. It lasts until
// SETTLE has passed without a press. It is on the window, so it stays when
// Turbo replaces the page.
const shield = {
  until: -Infinity,
  swallowed: false, // the last press of a mouse or finger went down on the shield
  pointers: new Set(), // the pointers that did, until they are let go
  down: new Set(), // Enter and Space, while they are down in a question
  held: new Set(), // the same, when they do nothing until they are let go

  up() {
    this.held = new Set(this.down)
    this.extend()
  },

  extend() {
    this.until = performance.now() + SETTLE
    document.documentElement.toggleAttribute("data-confirm-settling", true)
    // Only now: a page that always waits for this scrolls worse by touch.
    window.addEventListener("touchstart", goesDown, { capture: true, passive: false })
    clearTimeout(this.timer)
    this.timer = setTimeout(() => {
      window.removeEventListener("touchstart", goesDown, true)
      document.documentElement.removeAttribute("data-confirm-settling")
    }, SETTLE)
  },

  // By when it was pressed: a busy page can hear of it later.
  covers(event) { return event.timeStamp < this.until },

  async over() {
    while (performance.now() < this.until) {
      await new Promise((resolve) => setTimeout(resolve, this.until - performance.now()))
    }
  },

  // Decided once, as it goes down, for a whole press: the page hears all of it
  // or nothing, wherever and whenever it is let go. Half a press would leave
  // a drag going with nothing held down.
  goesDown(event) {
    if (!event.isTrusted) return // the page's own code, not a press
    if (event.type === "pointerdown") this.swallowed = false
    if (this.covers(event)) {
      this.swallowed = true
      this.extend()
    }
    if (event.type === "pointerdown") this.pointers[this.swallowed ? "add" : "delete"](event.pointerId)
    if (this.swallowed) stop(event)
  },

  goesUp(event) {
    if (!event.isTrusted) return
    const swallowed = "pointerId" in event ? this.pointers.delete(event.pointerId) : this.swallowed
    if (swallowed) stop(event)
  },

  // A click acts, so the end of a press from before the answer is no click.
  click(event) {
    if (event.isTrusted && (this.covers(event) || (event.detail > 0 && this.swallowed))) stop(event)
  },

  // Only the keys that press a button or send a form. In a field, Space types.
  key(event) {
    const { key, target, type } = event
    if (!event.isTrusted || (key !== "Enter" && key !== " ")) return
    if (type === "keyup") {
      this.down.delete(key)
      if (this.held.delete(key)) stop(event)
      return
    }
    if (key === " " && typesIn(target)) {
      this.held.delete(key)
      return
    }
    // macOS does not tell when a key pressed together with Command is let go.
    const tracked = !event.metaKey
    if (answerNow) {
      if (tracked) this.down.add(key)
    } else if (this.held.has(key)) {
      stop(event)
    } else if (this.covers(event)) {
      if (tracked) this.held.add(key)
      this.extend()
      stop(event)
    }
  },

  letGo() {
    this.down.clear()
    this.held.clear()
  }
}

// Where Space is a letter. Anything else is taken for something it presses.
const FIELDS = [ "textarea", "input:not([type])", ".lexxy-editor__content[contenteditable=true]",
  ...[ "text", "search", "email", "url", "tel", "password" ].map((type) => `input[type=${type}]`) ].join()

function typesIn(element) {
  return Boolean(element.matches?.(FIELDS))
}

function stop(event) {
  if (event.cancelable) event.preventDefault()
  event.stopImmediatePropagation()
}

const goesDown = (event) => shield.goesDown(event)
for (const type of [ "pointerdown", "mousedown" ]) window.addEventListener(type, goesDown, true)
for (const type of [ "pointerup", "pointercancel", "mouseup", "touchend", "touchcancel", "dragstart" ]) {
  window.addEventListener(type, (event) => shield.goesUp(event), true)
}
for (const type of [ "click", "auxclick", "dblclick" ]) window.addEventListener(type, (event) => shield.click(event), true)
for (const type of [ "keydown", "keypress", "keyup" ]) window.addEventListener(type, (event) => shield.key(event), true)
window.addEventListener("blur", () => shield.letGo())

// The browser sends this form by itself, and the page it brings has no shield.
function leavesPage(form, submitter) {
  return [ form, submitter ].some((element) => element?.closest("[data-turbo]")?.dataset.turbo === "false")
}

window.addEventListener("submit", async (event) => {
  const form = event.target
  const submitter = event.submitter
  const question = questionOf(form, submitter)
  if (question === null || form === approved) return

  stop(event)
  const before = snapshot(form, submitter)
  if (!await askFor(form, submitter, question)) return
  if (leavesPage(form, submitter)) {
    await shield.over()
    if (!form.isConnected || snapshot(form, submitter) !== before) return
  }

  approved = form
  try {
    form.requestSubmit(submitter)
  } finally {
    approved = null
  }
}, true)

// Turbo asks here for a form it was given. The one above has its answer.
Turbo.config.forms.confirm = async (question, form, submitter) => form === approved || askFor(form, submitter, question)
