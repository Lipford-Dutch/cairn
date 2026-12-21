import { Controller } from "@hotwired/stimulus"

// Keeps a form's role choice sensible. On the Members page the role shows
// only once a project is chosen, since a client must be on one. On a
// project's People tab, choosing someone who is a client elsewhere chooses
// Client for them. The server checks both whatever is sent.
export default class extends Controller {
  static targets = [ "project", "roleField", "person", "role" ]

  connect() {
    if (this.hasProjectTarget) this.projectChanged()
    if (this.hasPersonTarget) this.personChanged()
  }

  projectChanged() {
    if (!this.hasRoleFieldTarget) return

    const none = this.projectTarget.value === ""
    this.roleFieldTarget.hidden = none
    if (none && this.hasRoleTarget) this.roleTarget.value = "member"
  }

  personChanged() {
    if (!this.hasRoleTarget) return

    const option = this.personTarget.selectedOptions[0]
    this.roleTarget.value = option?.dataset.role || "member"
  }
}
