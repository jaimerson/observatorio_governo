import { Controller } from "@hotwired/stimulus"
import { readPreference, savePreference, redirectUrl } from "lib/locale_preference"

// The language dropdown (a <details>). Choosing a language stores it in localStorage;
// arriving on a page in another language than the stored one switches to it.
export default class extends Controller {
  static values = { current: String, supported: Array }

  connect() {
    const target = redirectUrl({
      href: window.location.href,
      preferred: readPreference(window.localStorage, this.supportedValue),
      current: this.currentValue,
      supported: this.supportedValue
    })
    if (target) window.location.replace(target)
  }

  choose(event) {
    savePreference(window.localStorage, event.currentTarget.dataset.locale, this.supportedValue)
  }

  close() {
    this.element.open = false
  }

  closeOutside(event) {
    if (!this.element.contains(event.target)) this.close()
  }
}
