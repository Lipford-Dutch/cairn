import { Controller } from "@hotwired/stimulus"

// Slide-over quick-peek drawer for board cards backed by <turbo-frame id="card_drawer">.
// Manages dialog semantics, focus move/restore, loading placeholder, and ?card=:id URL sync.
export default class extends Controller {
  static targets = [ "drawer", "backdrop", "frame" ]

  connect() {
    this.previousFocus = null
    this.onKeydown = (event) => {
      if (event.key === "Escape" && this.isOpen) {
        event.preventDefault()
        this.close()
      }
    }
    this.onFrameLoad = () => {
      if (!this.isOpen) return
      this.drawerTarget.removeAttribute("aria-busy")
      const focusable = this.drawerTarget.querySelector("[data-action*='card-drawer#close'], a[href], button:not([disabled]), input:not([disabled])")
      ;(focusable || this.drawerTarget).focus()
    }
    this.onPopstate = () => {
      const cardId = new URLSearchParams(window.location.search).get("card")
      if (cardId) {
        this.openCardById(cardId, { pushUrl: false })
      } else if (this.isOpen) {
        this.close({ syncUrl: false })
      }
    }

    document.addEventListener("keydown", this.onKeydown)
    window.addEventListener("popstate", this.onPopstate)
    if (this.hasFrameTarget) {
      this.frameTarget.addEventListener("turbo:frame-load", this.onFrameLoad)
    }

    const initialCardId = new URLSearchParams(window.location.search).get("card")
    if (initialCardId) {
      this.openCardById(initialCardId, { pushUrl: false })
    }
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKeydown)
    window.removeEventListener("popstate", this.onPopstate)
    if (this.hasFrameTarget) {
      this.frameTarget.removeEventListener("turbo:frame-load", this.onFrameLoad)
    }
  }

  open(event) {
    // Allow cmd/ctrl/shift/middle-click to open the full card page in a new tab.
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button !== 0) return

    this.previousFocus = document.activeElement
    const cardId = event.currentTarget.closest("[data-card-id]")?.dataset.cardId
    this.showDrawer({ cardId, pushUrl: true })
  }

  openCardById(cardId, { pushUrl = true } = {}) {
    const link = this.element.querySelector(`[data-card-id="${CSS.escape(cardId)}"] a[data-turbo-frame="card_drawer"]`)
    if (!link) return

    this.previousFocus = document.activeElement
    this.showDrawer({ cardId, pushUrl })
    if (this.hasFrameTarget) {
      this.frameTarget.src = link.href
    }
  }

  showDrawer({ cardId = null, pushUrl = true } = {}) {
    this.drawerTarget.hidden = false
    this.backdropTarget.hidden = false
    this.drawerTarget.setAttribute("aria-busy", "true")
    if (this.hasFrameTarget) {
      this.frameTarget.innerHTML = '<div class="card-drawer__loading" role="status" aria-live="polite"><p class="muted">Loading card…</p></div>'
    }
    requestAnimationFrame(() => {
      this.drawerTarget.classList.add("card-drawer--open")
      this.backdropTarget.classList.add("card-drawer-backdrop--open")
      this.drawerTarget.focus()
    })

    if (cardId && pushUrl) {
      this.setCardQueryParam(cardId, true)
    }
  }

  close({ syncUrl = true } = {}) {
    if (!this.isOpen) return
    this.drawerTarget.classList.remove("card-drawer--open")
    this.backdropTarget.classList.remove("card-drawer-backdrop--open")
    this.drawerTarget.hidden = true
    this.backdropTarget.hidden = true
    this.drawerTarget.removeAttribute("aria-busy")
    if (this.hasFrameTarget) {
      this.frameTarget.innerHTML = ""
      this.frameTarget.removeAttribute("src")
    }
    if (syncUrl) {
      this.setCardQueryParam(null, false)
    }
    if (this.previousFocus && this.previousFocus.isConnected && typeof this.previousFocus.focus === "function") {
      this.previousFocus.focus()
    }
    this.previousFocus = null
  }

  setCardQueryParam(cardId, push) {
    const url = new URL(window.location.href)
    if (cardId) {
      if (url.searchParams.get("card") === String(cardId)) return
      url.searchParams.set("card", cardId)
    } else {
      if (!url.searchParams.has("card")) return
      url.searchParams.delete("card")
    }
    if (push) {
      window.history.pushState({ cardDrawer: cardId }, "", url)
    } else {
      window.history.replaceState({}, "", url)
    }
  }

  get isOpen() {
    return this.hasDrawerTarget && !this.drawerTarget.hidden
  }
}
