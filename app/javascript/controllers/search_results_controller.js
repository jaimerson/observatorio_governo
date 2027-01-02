import { Controller } from "@hotwired/stimulus"
import { track } from "lib/track"

// Counts which deputy is opened from a page of search results, and how far down the results it was.
export default class extends Controller {
  static values = { offset: Number }

  choose(event) {
    const link = event.target.closest("a[data-deputy-id]")
    if (!link) return

    const links = [...this.element.querySelectorAll("a[data-deputy-id]")]
    track("search_result_click", {
      deputy_id: Number(link.dataset.deputyId),
      position: this.offsetValue + links.indexOf(link) + 1
    })
  }
}
