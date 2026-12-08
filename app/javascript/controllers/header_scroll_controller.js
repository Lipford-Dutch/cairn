import { Controller } from "@hotwired/stimulus"

// Adds a subtle scrolled shadow to the sticky header once the page scrolls.
export default class extends Controller {
  connect() {
    this.onScroll = () => {
      this.element.classList.toggle("site-header--scrolled", window.scrollY > 4)
    }
    window.addEventListener("scroll", this.onScroll, { passive: true })
    this.onScroll()
  }

  disconnect() {
    window.removeEventListener("scroll", this.onScroll)
  }
}
