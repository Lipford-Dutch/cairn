import { Controller } from "@hotwired/stimulus"

// Collapses and expands board columns to a slim 44px vertical rail,
// persisted per board in localStorage.
export default class extends Controller {
  static targets = [ "column" ]
  static values = { boardId: String }

  connect() {
    this.restore()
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
