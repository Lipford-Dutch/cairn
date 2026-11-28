import { Controller } from "@hotwired/stimulus"
import Sortable from "sortablejs"

// Drag to reorder on the to-do pages: to-dos within and between lists (group
// "todos"), or the lists themselves (group "lists"). Each draggable item names
// the URL that saves its place in data-sortable-url; a to-do's list says which
// list it is in data-todo-list-id; each group drags by its own handle. The
// server then tells every open page, this one too, to refresh, so the page
// shows the saved order.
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

  async save({ item, from, to, oldDraggableIndex, newDraggableIndex }) {
    if (from === to && oldDraggableIndex === newDraggableIndex) return

    const body = new FormData()
    body.append("position", newDraggableIndex)
    if (to.dataset.todoListId) body.append("todo_list_id", to.dataset.todoListId)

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
