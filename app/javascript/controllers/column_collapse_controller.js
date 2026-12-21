import { Controller } from "@hotwired/stimulus"

// Collapses and expands board columns to a slim 44px vertical rail,
// persisted per board in localStorage. A live refresh morphs the columns back
// to the server's markup, so the stored state is put back afterwards.
export default class extends Controller {
  static targets = [ "column" ]
  static values = { boardId: String }

  connect() {
    this.reapply = () => this.restore()
    // Carry the collapsed class onto the incoming column, so it does not
    // spring open and shut again while the morph runs.
    this.keepCollapsed = (event) => {
      const current = event.target
      if (current.classList?.contains("board-column--collapsed") && this.columnTargets.includes(current)) {
        event.detail.newElement?.classList?.add("board-column--collapsed")
      }
    }
    document.addEventListener("turbo:morph", this.reapply)
    document.addEventListener("turbo:before-morph-element", this.keepCollapsed)
    this.restore()
  }

  disconnect() {
    document.removeEventListener("turbo:morph", this.reapply)
    document.removeEventListener("turbo:before-morph-element", this.keepCollapsed)
  }

  toggle(event) {
    event.preventDefault()
    const column = event.currentTarget.closest("[data-column-collapse-target='column']")
    if (!column) return

    const id = column.dataset.collapseKey
    const collapsed = !column.classList.contains("board-column--collapsed")
    this.apply(column, collapsed)

    const stored = this.loadIds()
    if (collapsed) {
      stored.add(id)
    } else {
      stored.delete(id)
    }
    this.saveIds(stored)
  }

  restore() {
    const stored = this.loadIds()
    this.columnTargets.forEach((column) => {
      this.apply(column, stored.has(column.dataset.collapseKey))
    })
  }

  apply(column, collapsed) {
    column.classList.toggle("board-column--collapsed", collapsed)
    const toggle = column.querySelector(".board-column__collapse")
    if (toggle) {
      toggle.setAttribute("aria-expanded", collapsed ? "false" : "true")
      const name = column.querySelector("h2")?.textContent?.trim() || "column"
      toggle.setAttribute("aria-label", collapsed ? `Expand ${name}` : `Collapse ${name}`)
      toggle.setAttribute("title", collapsed ? `Expand ${name}` : `Collapse ${name}`)
    }
  }

  loadIds() {
    if (!this.hasBoardIdValue) return new Set()
    try {
      const raw = localStorage.getItem(`cairn-board-collapsed-${this.boardIdValue}`)
      return new Set(raw ? JSON.parse(raw).map(String) : [])
    } catch {
      return new Set()
    }
  }

  saveIds(ids) {
    if (!this.hasBoardIdValue) return
    try {
      localStorage.setItem(`cairn-board-collapsed-${this.boardIdValue}`, JSON.stringify(Array.from(ids)))
    } catch {
      // ignore storage errors
    }
  }
}
