import { Controller } from "@hotwired/stimulus"

// The same wording as the server's limit message.
function humanSize(bytes) {
  if (bytes < 1024) return `${bytes} Bytes`
  if (bytes < 1048576) return `${Math.round(bytes / 1024)} KB`
  return `${Math.round(bytes / 1048576)} MB`
}

// Formatted text in a project. Typing @ offers the project's members; arrow
// keys move, Enter or Tab picks, Escape closes, and the pick goes in as a
// mention the server records. Files come in through Trix itself (attach
// button, drag and drop, paste); one over the size limit is refused here
// before uploading, and the server refuses it again if it gets that far.
export default class extends Controller {
  static targets = [ "list", "note" ]
  static values = { members: Array, limit: Number }

  connect() {
    this.matches = []
    this.keydown = this.keydown.bind(this)
    this.update = this.update.bind(this)
    this.accept = this.accept.bind(this)
    this.uploadFailed = this.uploadFailed.bind(this)
    // Capture, so a key meant for the list never reaches the editor.
    this.element.addEventListener("keydown", this.keydown, true)
    this.element.addEventListener("trix-change", this.update)
    this.element.addEventListener("trix-selection-change", this.update)
    this.element.addEventListener("trix-blur", () => setTimeout(() => this.close(), 150))
    this.element.addEventListener("trix-file-accept", this.accept)
    this.element.addEventListener("direct-upload:error", this.uploadFailed)
    this.listTarget.addEventListener("mousedown", event => {
      const option = event.target.closest("[data-index]")
      if (!option) return
      event.preventDefault()
      this.choose(Number(option.dataset.index))
    })
  }

  disconnect() {
    this.element.removeEventListener("keydown", this.keydown, true)
  }

  get editor() {
    return this.element.querySelector("trix-editor")?.editor
  }

  // Looks back from the cursor for "@" and what follows it.
  update() {
    const editor = this.editor
    if (!editor) return
    const [ start, end ] = editor.getSelectedRange()
    if (start !== end) return this.close()

    const before = editor.getDocument().toString().slice(0, start)
    const match = before.match(/(^|\s)@([^\s@]{0,40})$/)
    if (!match) return this.close()

    const term = match[2].toLowerCase()
    this.range = [ start - match[2].length - 1, start ]
    this.matches = this.membersValue.filter(member =>
      member.name.toLowerCase().split(/\s+/).some(word => word.startsWith(term))).slice(0, 8)
    this.matches.length ? this.open() : this.close()
  }

  open() {
    this.active = 0
    this.render()
    this.listTarget.hidden = false
  }

  close() {
    this.matches = []
    this.listTarget.hidden = true
  }

  render() {
    this.listTarget.replaceChildren(...this.matches.map((member, index) => {
      const option = document.createElement("li")
      option.setAttribute("role", "option")
      option.setAttribute("aria-selected", index === this.active)
      option.dataset.index = index
      option.textContent = member.name
      return option
    }))
  }

  keydown(event) {
    if (this.listTarget.hidden || !this.matches.length) return

    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      const step = event.key === "ArrowDown" ? 1 : -1
      this.active = (this.active + step + this.matches.length) % this.matches.length
      this.render()
    } else if (event.key === "Enter" || event.key === "Tab") {
      this.choose(this.active)
    } else if (event.key === "Escape") {
      this.close()
    } else {
      return
    }
    event.preventDefault()
    event.stopPropagation()
  }

  choose(index) {
    const member = this.matches[index]
    const editor = this.editor
    if (!member || !editor) return

    editor.setSelectedRange(this.range)
    editor.insertAttachment(new window.Trix.Attachment({
      sgid: member.sgid, content: member.content, contentType: "application/vnd.cairn.mention"
    }))
    editor.insertString(" ")
    this.close()
  }

  accept(event) {
    if (event.file && event.file.size > this.limitValue) {
      event.preventDefault()
      this.say(`${event.file.name} is larger than the ${humanSize(this.limitValue)} limit.`)
    }
  }

  uploadFailed(event) {
    event.preventDefault()
    event.detail.attachment?.remove()
    this.say(`That file was not uploaded: ${event.detail.error}`)
  }

  say(message) {
    this.noteTarget.textContent = message
    this.noteTarget.hidden = false
  }
}
