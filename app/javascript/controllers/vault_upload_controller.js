import { Controller } from "@hotwired/stimulus"

// The upload dropzone in Docs & Files (v0.3). The file input covers the
// zone, so dropping files on it chooses them with no script at all; this
// lists what was chosen and highlights the zone while files are over it.
export default class extends Controller {
  static targets = [ "input", "zone", "chosen" ]

  list() {
    this.chosenTarget.replaceChildren(...Array.from(this.inputTarget.files).map((file) => {
      const item = document.createElement("li")
      item.textContent = `${file.name} · ${this.size(file.size)}`
      return item
    }))
  }

  over() {
    this.zoneTarget.classList.add("vault-dropzone--over")
  }

  leave() {
    this.zoneTarget.classList.remove("vault-dropzone--over")
  }

  size(bytes) {
    if (bytes < 1024) return `${bytes} B`
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`
    return `${(bytes / 1024 / 1024).toFixed(1)} MB`
  }
}
