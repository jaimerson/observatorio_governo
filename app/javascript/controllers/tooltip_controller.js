import { Controller } from "@hotwired/stimulus"

// A small explanation behind a button: CSS shows it on hover; a click or tap opens and closes it, and a click
// elsewhere, scrolling or Escape close it.
export default class extends Controller {
  static targets = ["button", "tip"]

  toggle() {
    this.#set(!this.tipTarget.hasAttribute("data-open"))
  }

  close() {
    this.#set(false)
  }

  closeOutside(event) {
    if (!this.element.contains(event.target)) this.close()
  }

  #set(open) {
    this.tipTarget.toggleAttribute("data-open", open)
    this.buttonTarget.setAttribute("aria-expanded", open)
  }
}
