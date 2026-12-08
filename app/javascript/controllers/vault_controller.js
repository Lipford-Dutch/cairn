import { Controller } from "@hotwired/stimulus"
import Sortable from "sortablejs"

// Docs & Files (v0.3): the Grid | List toggle (kept in localStorage), the
// filter box, and dragging folders and items into a manual order. Folders
// and items are ordered separately; each drop saves the whole order of its
// list to the order URL. A handle also moves its row with the arrow keys.
export default class extends Controller {
  static targets = [ "input", "entry", "folders", "items", "viewOption", "empty" ]
  static values = { orderUrl: String, folderId: String, movable: Boolean }

  connect() {
    this.applyView(this.savedView)
    this.sortables = []
    if (!this.movableValue) return

    if (this.hasFoldersTarget) this.sortables.push(this.makeSortable(this.foldersTarget))
    if (this.hasItemsTarget) this.sortables.push(this.makeSortable(this.itemsTarget))
  }

  disconnect() {
    this.sortables.forEach((sortable) => sortable.destroy())
    this.sortables = []
  }

  makeSortable(list) {
    return Sortable.create(list, {
      draggable: "[data-key], [data-folder-id]",
      handle: "[data-vault-handle]",
      animation: 150,
      forceFallback: true,
      onEnd: ({ oldDraggableIndex, newDraggableIndex }) => {
        if (oldDraggableIndex !== newDraggableIndex) this.persist(list)
      }
    })
  }

  filter() {
    const query = (this.hasInputTarget ? this.inputTarget.value : "").trim().toLowerCase()
    let visible = 0
    this.entryTargets.forEach((entry) => {
      const matches = query === "" || (entry.dataset.filterText || "").toLowerCase().includes(query)
      entry.hidden = !matches
      if (matches) visible += 1
    })
    this.sortables.forEach((sortable) => sortable.option("disabled", query !== ""))
    if (this.hasEmptyTarget) this.emptyTarget.hidden = query === "" || visible > 0
  }

  switchView(event) {
    const mode = event.currentTarget.dataset.viewMode === "list" ? "list" : "grid"
    try {
      localStorage.setItem("cairn-vault-view", mode)
    } catch {
      // Storage may be blocked; the view still changes for this page.
    }
    this.applyView(mode)
  }

  applyView(mode) {
    this.element.dataset.vaultView = mode
    this.viewOptionTargets.forEach((button) => {
      const active = button.dataset.viewMode === mode
      button.classList.toggle("segmented__option--active", active)
      button.setAttribute("aria-pressed", active ? "true" : "false")
    })
  }

  get savedView() {
    try {
      return localStorage.getItem("cairn-vault-view") === "list" ? "list" : "grid"
    } catch {
      return "grid"
    }
  }

  moveWithKeys(event) {
    const delta = { ArrowUp: -1, ArrowLeft: -1, ArrowDown: 1, ArrowRight: 1 }[event.key]
    if (!delta || !this.movableValue) return
    event.preventDefault()

    const row = event.currentTarget.closest("[data-key], [data-folder-id]")
    const list = row?.parentElement
    if (!list) return
    const rows = Array.from(list.children).filter((child) => child.matches("[data-key], [data-folder-id]"))
    const index = rows.indexOf(row) + delta
    if (index < 0 || index >= rows.length) return

    list.insertBefore(row, delta < 0 ? rows[index] : rows[index].nextSibling)
    event.currentTarget.focus()
    this.persist(list)
  }

  async persist(list) {
    const body = new FormData()
    if (this.folderIdValue) body.append("folder_id", this.folderIdValue)
    Array.from(list.children).forEach((row) => {
      if (row.dataset.folderId) body.append("folder_ids[]", row.dataset.folderId)
      else if (row.dataset.key) body.append("keys[]", row.dataset.key)
    })

    const response = await fetch(this.orderUrlValue, {
      method: "PATCH",
      body,
      headers: { "X-CSRF-Token": this.csrfToken, Accept: "application/json" },
      credentials: "same-origin"
    })
    if (!response.ok) window.Turbo.visit(window.location.href, { action: "replace" })
  }

  get csrfToken() {
    return document.querySelector("meta[name=csrf-token]")?.content
  }
}
