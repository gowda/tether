import { Controller } from "@hotwired/stimulus"
import { justify } from "../lib/justify"

// Packs its children into lines with no space left at the end of any line.
// Each child keeps at least its natural width; see lib/justify.
export default class extends Controller {
  connect() {
    this.width = null
    this.observer = new ResizeObserver(() => this.layout())
    this.observer.observe(this.element)
    document.fonts?.ready.then(() => this.refresh())
  }

  // Children or their text changed: measure again.
  refresh() {
    this.width = null
    this.layout()
  }

  disconnect() {
    this.observer.disconnect()
  }

  layout() {
    const lineWidth = this.element.clientWidth
    if (lineWidth === this.width) return
    this.width = lineWidth

    const boxes = Array.from(this.element.children)
    boxes.forEach((box) => { box.style.flex = "none" })
    const widths = boxes.map((box) => box.getBoundingClientRect().width)
    const gap = parseFloat(getComputedStyle(this.element).columnGap) || 0

    // A hair under each stretched width keeps float rounding from pushing a
    // box onto the next line; flex-grow gives the hair back.
    justify(widths, lineWidth, gap).flat().forEach((width, i) => {
      boxes[i].style.flex = `1 1 ${Math.max(width - 0.05, 0)}px`
    })
  }
}
