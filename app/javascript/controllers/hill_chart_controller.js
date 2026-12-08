import { Controller } from "@hotwired/stimulus"

// Drags points along the hill chart's curve. Each point's range input is
// the keyboard way to move it and the value that is saved: dragging moves
// the input, and letting go (or changing the input) submits its form.
export default class extends Controller {
  static targets = [ "svg", "point", "range", "form", "phase", "delta" ]
  static values = { width: Number, margin: Number, base: Number, peak: Number }

  grab(event) {
    const point = event.currentTarget
    this.dragging = point
    point.setPointerCapture(event.pointerId)
    point.classList.add("hill-chart__point--dragging")
    this.moveHandler = (moveEvent) => this.drag(moveEvent)
    this.dropHandler = () => this.drop()
    point.addEventListener("pointermove", this.moveHandler)
    point.addEventListener("pointerup", this.dropHandler, { once: true })
    point.addEventListener("pointercancel", this.dropHandler, { once: true })
    event.preventDefault()
  }

  drag(event) {
    if (!this.dragging) return
    const matrix = this.svgTarget.getScreenCTM()
    if (!matrix) return
    const x = (event.clientX - matrix.e) / matrix.a
    const span = this.widthValue - 2 * this.marginValue
    const position = Math.round(Math.min(100, Math.max(0, ((x - this.marginValue) / span) * 100)))
    this.place(this.dragging.dataset.hillChartKey, position)
  }

  drop() {
    const point = this.dragging
    if (!point) return
    this.dragging = null
    point.classList.remove("hill-chart__point--dragging")
    point.removeEventListener("pointermove", this.moveHandler)
    this.submit(point.dataset.hillChartKey)
  }

  preview(event) {
    this.place(event.target.dataset.hillChartKey, Number(event.target.value))
  }

  save(event) {
    const key = event.target.closest("form").dataset.hillChartKey
    this.submit(key)
  }

  place(key, position) {
    const x = this.xFor(position)
    const y = this.yFor(position)
    const point = this.pointTargets.find((target) => target.dataset.hillChartKey === key)
    if (point) point.setAttribute("transform", `translate(${x.toFixed(1)} ${y.toFixed(1)})`)
    const delta = this.deltaTargets.find((target) => target.dataset.hillChartKey === key)
    if (delta) { delta.setAttribute("x2", x.toFixed(1)); delta.setAttribute("y2", y.toFixed(1)) }
    const phase = position <= 49 ? "Figuring it out" : "Making it happen"
    const range = this.rangeTargets.find((target) => target.dataset.hillChartKey === key)
    if (range) {
      range.value = position
      range.setAttribute("aria-valuetext", `${position}: ${phase}`)
    }
    const label = this.phaseTargets.find((target) => target.dataset.hillChartKey === key)
    if (label) label.textContent = phase
  }

  submit(key) {
    const form = this.formTargets.find((target) => target.dataset.hillChartKey === key)
    if (form) form.requestSubmit()
  }

  xFor(position) {
    return this.marginValue + (this.widthValue - 2 * this.marginValue) * position / 100
  }

  yFor(position) {
    const t = position / 100
    return this.baseValue - (this.baseValue - this.peakValue) * Math.exp(-((t - 0.5) ** 2) / (2 * 0.16 ** 2))
  }
}
