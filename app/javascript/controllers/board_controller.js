import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import Sortable from "sortablejs"

// Moving cards on a board. Mouse and touch drag with SortableJS; with the
// keyboard, a card's move handle takes the arrow keys (up and down within the
// column, left and right across columns). Every move is saved with one PATCH
// to the card's placement; if the server refuses it the page reloads, so what
// is shown is always what is saved.
export default class extends Controller {
  static targets = [ "list", "status" ]
  static values = { group: String }

  connect() {
    this.sortables = this.listTargets.map(list => Sortable.create(list, {
      group: this.groupValue,
      draggable: ".card-tile",
      animation: 150,
      forceFallback: true,        // pointer events: the same on mouse and touch
      fallbackTolerance: 3,
      filter: ".bulk-select__box",  // Select mode's checkboxes click, never drag
      preventOnFilter: false,
      delay: 150,
      delayOnTouchOnly: true,     // a short press on touch, so swiping still scrolls
      ghostClass: "card-tile--ghost",
      chosenClass: "card-tile--chosen",
      onEnd: event => {
        if (event.from === event.to && event.oldIndex === event.newIndex) return
        const tiles = Array.from(event.to.querySelectorAll(":scope > .card-tile"))
        const newIndex = Math.max(0, tiles.indexOf(event.item))
        this.save(event.item, event.to, newIndex)
      }
    }))
  }

  disconnect() {
    this.sortables?.forEach(sortable => sortable.destroy())
  }

  moveWithKeys(event) {
    const moves = { ArrowUp: [ 0, -1 ], ArrowDown: [ 0, 1 ], ArrowLeft: [ -1, 0 ], ArrowRight: [ 1, 0 ] }
    const move = moves[event.key]
    if (!move) return
    event.preventDefault()

    const card = event.currentTarget.closest("[data-card-id]")
    const lists = this.listTargets
    const from = card.parentElement
    const listIndex = lists.indexOf(from)
    const cards = Array.from(from.querySelectorAll(":scope > .card-tile"))
    const index = cards.indexOf(card)
    let to = from, newIndex = index

    if (move[0] !== 0) {
      to = lists[listIndex + move[0]]
      if (!to) return
      const targetCards = Array.from(to.querySelectorAll(":scope > .card-tile"))
      newIndex = Math.min(index, targetCards.length)
    } else {
      newIndex = index + move[1]
      if (newIndex < 0 || newIndex >= cards.length) return
    }

    const sibling = Array.from(to.querySelectorAll(":scope > .card-tile")).filter(other => other !== card)[newIndex]
    to.insertBefore(card, sibling || null)
    card.querySelector(".card-tile__handle")?.focus()
    this.save(card, to, newIndex)
  }

  async save(card, list, position) {
    const title = card.querySelector(".card-tile__title")?.textContent
    this.updateCounts()
    const response = await Turbo.fetch(card.dataset.placementUrl, {
      method: "PATCH",
      headers: { "Content-Type": "application/json", "Accept": "application/json", "X-CSRF-Token": this.csrfToken },
      body: JSON.stringify({ placement: { column_id: list.dataset.columnId, position } })
    }).catch(() => null)

    if (response?.ok) {
      this.announce(`Moved ${title} to ${list.dataset.columnName}, place ${position + 1}.`)
    } else {
      this.announce(`Could not move ${title}.`)
      Turbo.visit(window.location.href, { action: "replace" })
    }
  }

  updateCounts() {
    this.listTargets.forEach(list => {
      const count = list.closest(".board-column")?.querySelector(".board-column__count")
      if (count) count.textContent = list.querySelectorAll(":scope > .card-tile").length
    })
  }

  announce(message) {
    if (this.hasStatusTarget) this.statusTarget.textContent = message
  }

  get csrfToken() {
    return document.querySelector("meta[name='csrf-token']")?.content
  }
}
