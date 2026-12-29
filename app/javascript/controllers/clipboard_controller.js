import { Controller } from "@hotwired/stimulus"

// Copies a configured string to the clipboard and briefly says on the button
// whether it did.
export default class extends Controller {
  static values = { text: String, copiedLabel: { type: String, default: "Copied" }, failedLabel: { type: String, default: "Not copied" } }

  copy(event) {
    event.preventDefault()
    const button = event.currentTarget
    const original = button.dataset.clipboardOriginal || button.textContent
    button.dataset.clipboardOriginal = original

    const report = (copied) => {
      button.textContent = copied ? this.copiedLabelValue : this.failedLabelValue
      clearTimeout(this._timer)
      this._timer = setTimeout(() => {
        button.textContent = original
      }, 2000)
    }

    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(this.textValue).then(() => true, () => this.fallbackCopy()).then(report)
    } else {
      report(this.fallbackCopy())
    }
  }

  // Without the clipboard API (plain http): true when the browser copied it.
  fallbackCopy() {
    const input = document.createElement("textarea")
    input.value = this.textValue
    input.setAttribute("readonly", "")
    input.style.position = "fixed"
    input.style.opacity = "0"
    document.body.appendChild(input)
    input.select()
    try {
      return document.execCommand("copy")
    } catch {
      return false
    } finally {
      document.body.removeChild(input)
    }
  }

  disconnect() {
    clearTimeout(this._timer)
  }
}
