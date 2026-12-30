import { Controller } from "@hotwired/stimulus"

// Adds the next page to the list as the "older" link comes near the screen. If a request fails the link stays, to be
// clicked, and nothing is retried by itself.
export default class extends Controller {
  static targets = ["list", "more", "link", "status"]

  connect() {
    this.observer = new IntersectionObserver((entries) => {
      if (entries.some((entry) => entry.isIntersecting)) this.load()
    }, { rootMargin: "600px 0px" })
    if (this.hasMoreTarget) this.observer.observe(this.moreTarget)
  }

  disconnect() {
    this.observer.disconnect()
  }

  async load(event) {
    event?.preventDefault()
    if (this.loading || !this.hasLinkTarget) return

    this.loading = true
    this.observer.disconnect()
    this.statusTarget.textContent = this.statusTarget.dataset.loading
    try {
      const response = await fetch(this.linkTarget.href, { headers: { Accept: "text/html" } })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)
      this.append(new DOMParser().parseFromString(await response.text(), "text/html"))
      this.statusTarget.textContent = ""
    } catch {
      this.statusTarget.textContent = this.statusTarget.dataset.failed
    } finally {
      this.loading = false
    }
  }

  append(page) {
    this.listTarget.append(...page.querySelectorAll('[data-infinite-scroll-target="list"] > li'))
    const next = page.querySelector('[data-infinite-scroll-target="more"]')
    if (!next) return this.moreTarget.remove()

    this.moreTarget.replaceWith(next)
    this.observer.observe(next) // observing anew reports at once if it is still on screen
  }
}
