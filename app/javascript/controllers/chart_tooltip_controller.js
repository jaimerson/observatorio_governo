import { Controller } from "@hotwired/stimulus"

// A tooltip for the points of an SVG chart. Each point (an element with data-chart-tooltip-label)
// shows the label next to itself on hover or keyboard focus. The chart itself is drawn by the server.
export default class extends Controller {
  static targets = ["tip"]

  show(event) {
    const point = event.currentTarget
    const box = this.element.getBoundingClientRect()
    const spot = point.getBoundingClientRect()

    this.tipTarget.textContent = point.dataset.chartTooltipLabel
    this.tipTarget.hidden = false

    const tip = this.tipTarget.getBoundingClientRect()
    const centre = spot.left - box.left + spot.width / 2
    const left = Math.min(Math.max(centre - tip.width / 2, 0), box.width - tip.width)
    this.tipTarget.style.left = `${left}px`
    this.tipTarget.style.top = `${spot.top - box.top - tip.height - 8}px`
  }

  hide() {
    this.tipTarget.hidden = true
  }
}
