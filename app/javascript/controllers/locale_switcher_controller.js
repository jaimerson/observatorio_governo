import { Controller } from "@hotwired/stimulus"

// The language dropdown (a <details> of plain links): closes on Escape and on a click
// outside. Choosing a language is just following a link (?locale=); the server saves the
// preference in a cookie when the visitor accepted cookies, so nothing is stored here.
export default class extends Controller {
  close() {
    this.element.open = false
  }

  closeOutside(event) {
    if (!this.element.contains(event.target)) this.close()
  }
}
