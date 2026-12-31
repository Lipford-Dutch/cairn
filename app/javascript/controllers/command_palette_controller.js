import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// The command palette (v0.2). ⌘K or Ctrl+K anywhere but the editor (where
// it makes a link), or "/" when the person is not typing in a field or the
// editor, opens the <dialog>; anything marked
// data-command-palette-open (the top bar's trigger) opens it too. Typing
// loads matches into the results frame from /jump; the arrow keys move
// through them, Enter opens one (or advances a quick-create step), ⌘Enter
// searches everything and Escape closes the palette.
export default class extends Controller {
  static targets = [ "dialog", "input", "frame", "option", "key", "modKey" ]
  static values = { url: String }

  superseded = new WeakSet()

  connect() {
    this.index = 0
    this.stepUrl = null
    this.shortcut = this.shortcut.bind(this)
    this.openFromLink = this.openFromLink.bind(this)
    // The capture phase, so "/" is taken before the header search sees it.
    window.addEventListener("keydown", this.shortcut, true)
    document.addEventListener("click", this.openFromLink)
    if (!/Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent)) {
      if (this.hasKeyTarget) this.keyTarget.textContent = "Ctrl K"
      this.modKeyTargets.forEach((el) => { el.textContent = "Ctrl" })
    }
  }

  disconnect() {
    this.releasePointer()
    window.removeEventListener("keydown", this.shortcut, true)
    document.removeEventListener("click", this.openFromLink)
    clearTimeout(this.timer)
  }

  shortcut(event) {
    if (this.dialogTarget.open || event.defaultPrevented || document.querySelector(".confirm-dialog[open]")) return

    const combo = (event.metaKey || event.ctrlKey) && !event.altKey && !event.shiftKey && event.key.toLowerCase() === "k" &&
      !event.target.closest?.("lexxy-editor")
    const slash = event.key === "/" && !event.metaKey && !event.ctrlKey && !event.altKey && !this.typing(event.target)
    if (!combo && !slash) return

    event.preventDefault()
    event.stopPropagation()
    this.open()
  }

  openFromLink(event) {
    if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey) return
    if (!event.target.closest?.("[data-command-palette-open]")) return

    event.preventDefault()
    this.open()
  }

  open() {
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
    this.enterStep(null, this.inputTarget.value)
    this.inputTarget.select()
  }

  close() {
    if (this.dialogTarget.open) this.dialogTarget.close()
  }

  closed() {
    this.enterOnLoad = false
    this.releasePointer()
    clearTimeout(this.timer)
    this.stepUrl = null
  }

  // A click on the backdrop (the dialog itself, outside its content) closes it.
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }

  search() {
    this.enterOnLoad = false
    this.releasePointer()
    this.chosen = null
    this.clearHighlight()
    this.typed = this.inputTarget.value.trim() !== ""
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.load(), 120)
  }

  // `chosen` is the match the person moved to. Matches that arrive after that
  // (a slow answer to the last letter typed) keep it, if it is still there.
  //
  // `asked` is the address of the last question, and only its answer counts. The
  // frame's src does not tell: an earlier search is not cancelled if it began
  // while the matches before it were being drawn, and its answer changes src.
  // So it is in Turbo 8.0.23. Turbo's main branch, seen at 5fef20d in December
  // 2026, does cancel it; with a release of that, this check does no harm.
  load() {
    clearTimeout(this.timer)
    this.timer = null
    const url = new URL(this.stepUrl || this.urlValue, window.location.origin)
    const query = this.inputTarget.value.trim()
    if (query) {
      url.searchParams.set("q", query)
    } else {
      url.searchParams.delete("q")
    }

    this.failed = false
    this.asked = url.href
    // Compared with src, not asked: a late answer changes src, and reload() asks
    // for src again.
    if (this.frameTarget.src === url.href) this.frameTarget.reload()
    else this.frameTarget.src = url.href
  }

  // Whether this is the address last asked for. A proxy may pass it on written
  // differently, so this compares what it says and not how.
  isAsked(address) {
    const [ given, asked ] = [ address, this.asked ].map((written) => {
      const { pathname, searchParams } = new URL(written, location.origin)
      searchParams.sort()
      return `${pathname}?${searchParams}`
    })
    return given === asked
  }

  requestFailed(event) {
    // Link prefetches also bubble through the frame.
    if (event.target !== this.frameTarget || event.detail.fetchResponse?.succeeded) return
    event.preventDefault()
    const { url } = event.detail.fetchResponse?.response ?? event.detail.request ?? {}
    if (url && !this.isAsked(url)) return
    this.failed = true
    if (this.enterOnLoad && this.dialogTarget.open && !this.stepUrl) this.searchEverything()
    this.enterOnLoad = false
  }

  // Turbo handles a cancelled fetch, but the response body can still be
  // reading when the next query replaces it. Only that signal's own error
  // belongs to this frame. Leave every other rejection visible.
  trackSearch(event) {
    const frame = event.target
    if (frame !== this.frameTarget) return
    const { fetchOptions: { signal }, url } = event.detail
    signal.addEventListener("abort", () => {
      if (signal.reason?.name === "AbortError" && this.asked !== url.href) {
        this.superseded.add(signal.reason)
      }
    }, { once: true })
  }

  ignoreSupersededSearch(event) {
    if (this.superseded.has(event.reason)) event.preventDefault()
  }

  loaded() {
    const autofocus = this.frameTarget.querySelector("[data-command-palette-autofocus]")
    if (autofocus) {
      autofocus.focus()
      return
    }
    if (this.enterOnLoad && this.dialogTarget.open) this.go()
  }

  // Only a deliberate move or press counts. Typing can put a new result
  // under a stationary mouse, which must not hold up the next search.
  hover(event) {
    if (this.pointed === event.currentTarget) return
    this.enterOnLoad = false
    this.pointed = event.currentTarget
    const index = this.optionTargets.indexOf(event.currentTarget)
    if (index >= 0) {
      this.chosen = event.currentTarget.getAttribute("href")
      this.index = index
      this.highlight(false)
    }
  }

  // A filtered list can move a link onto another row or even shrink the
  // dialog out from under it. Finish the gesture before replacing that link.
  beforeRender(event) {
    if (this.pointed) {
      event.preventDefault()
      this.resume = event.detail.resume
    }
    // Choosing a step can make results obsolete before they render, held or not.
    const render = event.detail.render
    event.detail.render = (frame, incoming) => {
      if (!this.isAsked(incoming.dataset.answers)) return
      render(frame, incoming)
      // Enter can arrive before turbo:frame-load. Restore the choice now.
      if (this.timer && !this.chosen) return this.clearHighlight()
      const chosen = this.optionTargets.findIndex((option) => option.getAttribute("href") === this.chosen)
      if (chosen < 0) this.chosen = null
      this.index = Math.max(0, chosen)
      this.highlight()
    }
  }

  releasePointer() {
    this.pointed = null
    this.resume?.()
    this.resume = null
  }

  choose(event) {
    this.enterOnLoad = false
    this.releasePointer()
    const option = event.currentTarget
    if (option.dataset.paletteStep === "true") {
      event.preventDefault()
      this.enterStep(option.getAttribute("href"))
    } else {
      this.close()
    }
  }

  back(event) {
    event.preventDefault()
    const link = event.currentTarget
    this.enterStep(link.dataset.paletteRoot === "true" ? null : link.getAttribute("href"))
  }

  setFormAction(event) {
    const select = event.currentTarget
    if (select.form && select.value) select.form.action = select.value
  }

  enterStep(href, query = "") {
    this.releasePointer()
    this.enterOnLoad = false
    this.typed = false
    this.chosen = null
    this.stepUrl = href
    this.inputTarget.value = query
    this.frameTarget.replaceChildren()
    this.inputTarget.removeAttribute("aria-activedescendant")
    this.load()
    this.inputTarget.focus()
  }

  navigate(event) {
    if (event.key === "Enter" && event.repeat) {
      event.preventDefault()
      return
    }
    this.enterOnLoad = false
    this.releasePointer()
    switch (event.key) {
      case "ArrowDown":
        event.preventDefault()
        this.move(1)
        break
      case "ArrowUp":
        event.preventDefault()
        this.move(-1)
        break
      case "Backspace":
        if (this.stepUrl && !this.inputTarget.value) {
          const backLink = this.frameTarget.querySelector(".command-palette__back")
          if (backLink) {
            event.preventDefault()
            backLink.click()
          }
        }
        break
      case "Enter":
        event.preventDefault()
        if (event.metaKey || event.ctrlKey) {
          this.searchEverything()
        } else {
          this.go()
        }
        break
      case "Escape":
        event.preventDefault()
        this.close()
        break
    }
  }

  submit(event) {
    event.preventDefault()
    this.go()
  }

  go() {
    // A deliberate selection wins immediately. Only typing at this step can
    // queue Enter, never opening the palette or advancing to a project picker.
    this.releasePointer()
    this.enterOnLoad = false
    if (!this.chosen && this.timer) this.load()
    const list = this.frameTarget.querySelector("[role=listbox]")
    const option = list?.querySelector('[aria-selected="true"]')
    if (!option || (!this.chosen && !this.isAsked(list.dataset.resultsFor))) {
      if (this.failed) {
        if (!this.stepUrl) return this.searchEverything()
        this.load()
      }
      this.enterOnLoad = this.typed
      return
    }

    if (option.dataset.paletteStep === "true") {
      this.enterStep(option.getAttribute("href"))
      return
    }

    this.close()
    Turbo.visit(option.getAttribute("href"))
  }

  // ⌘Enter or Ctrl+Enter skips the matches and searches for what was typed.
  searchEverything() {
    const query = this.inputTarget.value.trim()
    if (!query) return

    this.close()
    Turbo.visit(`/search?q=${encodeURIComponent(query)}`)
  }

  move(step) {
    const count = this.optionTargets.length
    if (count === 0) return

    this.index = (this.index + step + count) % count
    this.chosen = this.optionTargets[this.index].getAttribute("href")
    this.highlight()
  }

  clearHighlight() {
    this.index = 0
    this.frameTarget.querySelector('[aria-selected="true"]')?.setAttribute("aria-selected", "false")
    this.inputTarget.removeAttribute("aria-activedescendant")
  }

  highlight(scroll = true) {
    this.optionTargets.forEach((option, index) => {
      option.setAttribute("aria-selected", index === this.index ? "true" : "false")
    })
    const active = this.optionTargets[this.index]
    if (active) {
      this.inputTarget.setAttribute("aria-activedescendant", active.id)
      if (scroll) active.scrollIntoView({ block: "nearest" })
    } else {
      this.inputTarget.removeAttribute("aria-activedescendant")
    }
  }

  typing(target) {
    return target instanceof Element && target.closest("input, textarea, select, lexxy-editor, [contenteditable]")
  }
}
