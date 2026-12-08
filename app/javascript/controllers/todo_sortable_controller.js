import { Controller } from "@hotwired/stimulus"
import Sortable from "sortablejs"

// Drag and keyboard reordering for to-dos, to-do lists, card steps, and notes.
// Each draggable item names the URL that saves its place in data-sortable-url;
// a to-do's list says which list it is in data-todo-list-id, and which group
// of it in data-todo-group-id (empty for none); each group drags
// by its own handle.
export default class extends Controller {
  static values = { group: String, handle: String }

  connect() {
    this.sortable = Sortable.get(this.element) || Sortable.create(this.element, {
      group: this.groupValue,
      draggable: "[data-sortable-url]",
      handle: this.handleValue,
      animation: 150,
      forceFallback: true,
      onEnd: (event) => this.save(event)
    })
  }

  // Dragging a list moves the to-do lists inside it, which disconnects and
  // reconnects their controllers. Destroying a Sortable then would cancel the
  // drag in progress, so keep it while the element is still in the page.
  disconnect() {
    if (!this.element.isConnected) this.sortable.destroy()
  }

  moveWithKeys(event) {
    const delta = event.key === "ArrowUp" ? -1 : (event.key === "ArrowDown" ? 1 : 0)
    if (delta === 0) return
    event.preventDefault()

    const item = event.currentTarget.closest("[data-sortable-url]")
    if (!item || item.parentElement !== this.element) return

    const items = Array.from(this.element.children).filter((child) => child.matches("[data-sortable-url]"))
    const oldIndex = items.indexOf(item)
    const newIndex = oldIndex + delta
    if (newIndex < 0 || newIndex >= items.length) return

    const sibling = items.filter((other) => other !== item)[newIndex]
    this.element.insertBefore(item, sibling || null)
    event.currentTarget.focus()
    this.persist(item, this.element, newIndex)
  }

  async save({ item, from, to, oldDraggableIndex, newDraggableIndex }) {
    if (from === to && oldDraggableIndex === newDraggableIndex) return
    await this.persist(item, to, newDraggableIndex)
  }

  async persist(item, to, position) {
    const body = new FormData()
    body.append("position", position)
    if (to.dataset.todoListId) body.append("todo_list_id", to.dataset.todoListId)
    if ("todoGroupId" in to.dataset) body.append("todo_group_id", to.dataset.todoGroupId)

    const response = await fetch(item.dataset.sortableUrl, {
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
