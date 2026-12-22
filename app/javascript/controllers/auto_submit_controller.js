import { Controller } from "@hotwired/stimulus"

// Submits its form shortly after the visitor stops typing, so a search needs no button. Pressing
// Enter still submits it (the form works without JavaScript too).
export default class extends Controller {
  static values = { delay: { type: Number, default: 300 } }

  queue() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.element.requestSubmit(), this.delayValue)
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
