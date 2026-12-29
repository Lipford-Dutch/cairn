import ViewToggleController from "controllers/view_toggle"

// Client-side filter and Grid | List view toggle for the projects index.
export default class extends ViewToggleController {
  static targets = [ "input", "item", "group", "empty" ]
  static viewStorageKey = "cairn-projects-view"
  static viewAttribute = "projectsView"
  static defaultView = "list"

  filter() {
    const query = (this.hasInputTarget ? this.inputTarget.value : "").trim().toLowerCase()
    let visible = 0

    this.itemTargets.forEach((item) => {
      const hay = (item.dataset.projectFilterText || "").toLowerCase()
      const matches = query === "" || hay.includes(query)
      item.hidden = !matches
      if (matches) visible += 1
    })

    this.groupTargets.forEach((group) => {
      const anyVisible = Array.from(group.querySelectorAll("[data-projects-view-target='item']")).some((el) => !el.hidden)
      group.hidden = !anyVisible
    })

    if (this.hasEmptyTarget) {
      this.emptyTarget.hidden = visible > 0 || query === ""
    }
  }
}
