import { Controller } from "@hotwired/stimulus"

// The same wording as the server's limit message.
function humanSize(bytes) {
  if (bytes < 1024) return `${bytes} Bytes`
  if (bytes < 1048576) return `${Math.round(bytes / 1024)} KB`
  return `${Math.round(bytes / 1048576)} MB`
}

// Formatted text in a project, around a <lexxy-editor>. Typing @ is Lexxy's
// own <lexxy-prompt> (see FormattedTextHelper). Files come in through Lexxy
// (attach button, drag and drop, paste) and upload to /uploads; one over the
// size limit is refused here before uploading, and the server refuses it
// again if it gets that far. A failed upload is said in the note.
export default class extends Controller {
  static targets = [ "note" ]
  static values = { limit: Number }

  accept(event) {
    const file = event.detail?.file
    if (file && file.size > this.limitValue) {
      event.preventDefault()
      this.say(`${file.name} is larger than the ${humanSize(this.limitValue)} limit.`)
    }
  }

  uploaded(event) {
    const { file, error } = event.detail || {}
    if (error) this.say(`${file?.name || "That file"} was not uploaded: ${error}`)
  }

  say(message) {
    this.noteTarget.textContent = message
    this.noteTarget.hidden = false
  }
}
