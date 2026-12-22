import { Controller } from "@hotwired/stimulus"

// Where a label sits above its dot, and the least space above and beside
// another label, in the drawing's own units.
const LABEL_Y = -18
const LABEL_GAP = 2
const LABEL_SPACE = 12

// Drags points along the hill chart's curve. Each point's range input is
// the keyboard way to move it and the value that is saved: dragging moves
// the input, and letting go (or changing the input) submits its form.
// Names that would overlap stack upwards, and the drawing grows to hold them.
export default class extends Controller {
  static targets = [ "svg", "point", "range", "form", "phase", "delta" ]
  static values = { width: Number, height: Number, margin: Number, base: Number, peak: Number }

  connect() {
    if (!this.hasSvgTarget) return
    // Words change size with the window, and once the page's font arrives.
    this.resizeObserver = new ResizeObserver(([ entry ]) => {
      if (entry.contentRect.width === this.drawnWidth) return
      this.drawnWidth = entry.contentRect.width
      this.layoutLabels()
    })
    this.resizeObserver.observe(this.svgTarget)
    document.fonts?.ready.then(() => { if (this.element.isConnected) this.layoutLabels() })
  }

  disconnect() {
    this.resizeObserver?.disconnect()
  }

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
    this.layoutLabels()
  }

  // Lifts each name until it is clear of the names and dots placed before it,
  // and slides it sideways when it would run off the drawing. The point being
  // dragged goes last, so the others stay where they are.
  layoutLabels() {
    const points = this.pointTargets.map((element) => {
      const { e: x, f: y } = element.transform.baseVal.consolidate().matrix
      return { element, x, y, label: element.querySelector(".hill-chart__label"), radius: element.querySelector(".hill-chart__dot").r.baseVal.value }
    })
    points.sort((a, b) => (a.element === this.dragging) - (b.element === this.dragging))

    const placed = []
    let top = 0
    points.forEach((point) => {
      const { label } = point
      const x = Number(label.dataset.x ??= label.getAttribute("x"))
      label.setAttribute("x", x)
      label.setAttribute("y", LABEL_Y)
      const box = label.getBBox()
      const left = Math.min(Math.max(point.x + box.x, 0), Math.max(this.widthValue - box.width, 0))
      label.setAttribute("x", x + left - point.x - box.x)

      const dots = points.filter((other) => Math.hypot(other.x - point.x, other.y - point.y) > other.radius * 2)
        .map(({ x, y, radius }) => ({ left: x - radius, right: x + radius, top: y - radius, bottom: y + radius }))
      const spot = { left, right: left + box.width, top: point.y + box.y, bottom: point.y + box.y + box.height }
      const inTheWay = () => [ ...placed, ...dots ].find((other) =>
        spot.left < other.right + LABEL_SPACE && other.left < spot.right + LABEL_SPACE && spot.top < other.bottom && other.top < spot.bottom)
      for (let other = inTheWay(); other; other = inTheWay()) {
        spot.top = other.top - box.height - LABEL_GAP
        spot.bottom = spot.top + box.height
      }
      label.setAttribute("y", LABEL_Y + spot.top - (point.y + box.y))
      placed.push(spot)
      top = Math.min(top, spot.top)
    })
    top = Math.floor(top)
    this.svgTarget.setAttribute("viewBox", `0 ${top} ${this.widthValue} ${this.heightValue - top}`)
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
