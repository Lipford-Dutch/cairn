import CardFilterController from "controllers/card_filter"

// The Board view's filter: hides tiles, and counts "shown/all" on each column.
export default class extends CardFilterController {
  show(matches, active) {
    this.element.querySelectorAll(".board-column[data-collapse-key]").forEach((column) => {
      const cards = Array.from(column.querySelectorAll(".card-tile"))
      cards.forEach((card) => { card.hidden = !matches(card) })

      const visible = cards.filter((card) => !card.hidden).length
      const countEl = column.querySelector(".board-column__count")
      if (countEl) {
        countEl.textContent = active ? `${visible}/${cards.length}` : `${cards.length}`
      }
    })
  }
}
