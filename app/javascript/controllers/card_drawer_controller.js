import { Controller } from "@hotwired/stimulus"

// Slide-over quick-peek drawer for board cards backed by <turbo-frame id="card_drawer">.
export default class extends Controller {
  static targets = [ "drawer", "backdrop", "frame" ]

  connect() {
    this.onKeydown = (event) => {
      if (event.key === "Escape" && this.isOpen) {
        event.preventDefault()
        this.close()
      }
    }
    document.addEventListener("keydown", this.onKeydown)
  }

  disconnect() {
    document.removeEventListener("keydown", this.onKeydown)
  }

  open(event) {
    // Allow cmd/ctrl/shift/middle-click to open the full card page in a new tab.
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button !== 0) return

    this.drawerTarget.hidden = false
    this.backdropTarget.hidden = false
    requestAnimationFrame(() => {
      this.drawerTarget.classList.add("card-drawer--open")
      this.backdropTarget.classList.add("card-drawer-backdrop--open")
    })
  }

  close() {
    if (!this.isOpen) return
    this.drawerTarget.classList.remove("card-drawer--open")
    this.backdropTarget.classList.remove("card-drawer-backdrop--open")
    this.drawerTarget.hidden = true
    this.backdropTarget.hidden = true
    if (this.hasFrameTarget) {
      this.frameTarget.innerHTML = ""
      this.frameTarget.removeAttribute("src")
    }
  }

  get isOpen() {
    return this.hasDrawerTarget && !this.drawerTarget.hidden
  }
}
