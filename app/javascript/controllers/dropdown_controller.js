import { Controller } from "@hotwired/stimulus"

// The header's <details> dropdowns (language, account): close on Escape and on a click
// outside. Nothing is stored here.
export default class extends Controller {
  close() {
    this.element.open = false
  }

  closeOutside(event) {
    if (!this.element.contains(event.target)) this.close()
  }
}
