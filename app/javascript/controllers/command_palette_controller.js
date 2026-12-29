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
    if (this.dialogTarget.open || event.defaultPrevented) return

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
    this.stepUrl = null
    this.enterOnLoad = false
    this.chosen = null
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
    this.inputTarget.focus()
    this.inputTarget.select()
    this.load()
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
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.load(), 120)
  }

  // `chosen` is the match the person moved to. Matches that arrive after that
  // (a slow answer to the last letter typed) keep it, if it is still there.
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

    const nextSrc = url.href
    if (this.frameTarget.getAttribute("src") === nextSrc) {
      if (!this.frameTarget.innerHTML.trim()) this.frameTarget.reload()
    } else {
      this.frameTarget.src = nextSrc
    }
  }

  loaded() {
    const autofocus = this.frameTarget.querySelector("[data-command-palette-autofocus]")
    if (autofocus) {
      autofocus.focus()
      return
    }
    this.index = Math.max(0, this.optionTargets.findIndex((option) => option.getAttribute("href") === this.chosen))
    this.highlight()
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
      this.index = index
      this.highlight(false)
    }
  }

  // A filtered list can move a link onto another row or even shrink the
  // dialog out from under it. Finish the gesture before replacing that link.
  beforeRender(event) {
    if (!this.pointed) return
    const href = this.pointed.getAttribute("href")
    const matches = event.detail.newFrame.querySelectorAll("[role=option]")
    if (![...matches].some(option => option.getAttribute("href") === href)) return

    event.preventDefault()
    this.resume = event.detail.resume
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
    this.chosen = null
    clearTimeout(this.timer)
    const link = event.currentTarget
    this.stepUrl = link.dataset.paletteRoot === "true" ? null : link.getAttribute("href")
    this.inputTarget.value = ""
    this.load()
    this.inputTarget.focus()
  }

  setFormAction(event) {
    const select = event.currentTarget
    if (select.form && select.value) select.form.action = select.value
  }

  enterStep(href) {
    this.chosen = null
    clearTimeout(this.timer)
    this.stepUrl = href
    this.inputTarget.value = ""
    this.load()
    this.inputTarget.focus()
  }

  navigate(event) {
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
    // Enter can beat both the debounce and the response. Never act on the
    // previous query, or on a result the person has since dismissed.
    this.releasePointer()
    if (this.timer) this.load()
    const list = this.frameTarget.querySelector("[role=listbox]")
    this.enterOnLoad = !list || location.origin + list.dataset.resultsFor !== this.frameTarget.src
    if (this.enterOnLoad) return

    const option = list.querySelector('[aria-selected="true"]')
    if (option && option.dataset.paletteStep === "true") {
      this.enterStep(option.getAttribute("href"))
      return
    }

    const query = this.inputTarget.value.trim()
    const href = option ? option.getAttribute("href") : (query ? `/search?q=${encodeURIComponent(query)}` : null)
    if (!href) return

    this.close()
    Turbo.visit(href)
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
