import { Controller } from "@hotwired/stimulus"

// Swaps a photo that can't be loaded for a stand-in image (the `src` value).
export default class extends Controller {
  static values = { src: String }

  connect() {
    // It may have failed before we got here, in which case no error event is coming.
    if (this.element.complete && this.element.naturalWidth === 0) this.replace()
  }

  replace() {
    if (this.element.getAttribute("src") !== this.srcValue) this.element.setAttribute("src", this.srcValue)
  }
}
