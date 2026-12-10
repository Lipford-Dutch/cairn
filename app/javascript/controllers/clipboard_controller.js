import { Controller } from "@hotwired/stimulus"

// Copies a configured string to the clipboard and briefly confirms on the button.
export default class extends Controller {
  static values = { text: String, copiedLabel: { type: String, default: "Copied" } }

  copy(event) {
    event.preventDefault()
    const button = event.currentTarget
    const original = button.dataset.clipboardOriginal || button.textContent
    button.dataset.clipboardOriginal = original

    const confirm = () => {
      button.textContent = this.copiedLabelValue
      clearTimeout(this._timer)
      this._timer = setTimeout(() => {
        button.textContent = original
      }, 2000)
    }

    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(this.textValue).then(confirm).catch(() => this.fallbackCopy(confirm))
    } else {
      this.fallbackCopy(confirm)
    }
  }

  fallbackCopy(onDone) {
    const input = document.createElement("textarea")
    input.value = this.textValue
    input.setAttribute("readonly", "")
    input.style.position = "fixed"
    input.style.opacity = "0"
    document.body.appendChild(input)
    input.select()
    try {
      document.execCommand("copy")
      onDone()
    } finally {
      document.body.removeChild(input)
    }
  }

  disconnect() {
    clearTimeout(this._timer)
  }
}
