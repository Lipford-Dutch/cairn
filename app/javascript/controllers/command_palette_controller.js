import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// The command palette (v0.2). ⌘K or Ctrl+K anywhere but the editor (where
// it makes a link), or "/" when the person is not typing in a field or the
// editor, opens the <dialog>; anything marked
// data-command-palette-open (the top bar's trigger) opens it too. Typing
// loads matches into the results frame from /jump; the arrow keys move
// through them, Enter opens one, ⌘Enter searches everything and Escape
// closes the palette.
export default class extends Controller {
  static targets = [ "dialog", "input", "frame", "option", "key", "modKey" ]
  static values = { url: String }

  connect() {
    this.index = 0
    this.shortcut = this.shortcut.bind(this)
    this.openFromLink = this.openFromLink.bind(this)
    // The capture phase, so "/" is taken before the header search sees it.
    window.addEventListener("keydown", this.shortcut, true)
    document.addEventListener("click", this.openFromLink)
    if (!/Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent)) {
      if (this.hasKeyTarget) this.keyTarget.textContent = "Ctrl K"
      this.modKeyTargets.forEach((key) => { key.textContent = "Ctrl" })
    }
  }

  disconnect() {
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
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
    this.inputTarget.focus()
    this.inputTarget.select()
    this.load()
  }

  close() {
    if (this.dialogTarget.open) this.dialogTarget.close()
  }

  closed() {
    clearTimeout(this.timer)
  }

  // A click on the backdrop (the dialog itself, outside its content) closes it.
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }

  search() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.load(), 120)
  }

  load() {
    const url = new URL(this.urlValue, window.location.origin)
    const query = this.inputTarget.value.trim()
    if (query) url.searchParams.set("q", query)

    if (this.frameTarget.getAttribute("src") === url.pathname + url.search) {
      if (!this.frameTarget.innerHTML.trim()) this.frameTarget.reload()
    } else {
      this.frameTarget.src = url.pathname + url.search
    }
  }

  loaded() {
    this.index = 0
    this.highlight()
  }

  hover(event) {
    const index = this.optionTargets.indexOf(event.currentTarget)
    if (index >= 0) {
      this.index = index
      this.highlight(false)
    }
  }

  navigate(event) {
    switch (event.key) {
      case "ArrowDown":
        event.preventDefault()
        this.move(1)
        break
      case "ArrowUp":
        event.preventDefault()
        this.move(-1)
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

  // Enter before any matches have loaded searches for what was typed.
  submit(event) {
    event.preventDefault()
    this.go()
  }

  go() {
    const option = this.optionTargets[this.index]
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
    return target instanceof Element && target.closest("input, textarea, select, trix-editor, lexxy-editor, [contenteditable]")
  }
}
