import { Controller } from "@hotwired/stimulus"

// Tells screen reader users when another page of the feed has loaded (Turbo's lazy frames do the loading).
export default class extends Controller {
  static targets = ["status"]
  static values = { loaded: String }

  announce() {
    this.statusTarget.textContent = ""
    this.statusTarget.textContent = this.loadedValue
  }
}
