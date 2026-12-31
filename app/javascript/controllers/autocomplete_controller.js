import { Controller } from "@hotwired/stimulus"
import { SearchSession } from "lib/search_session"
import { track } from "lib/track"

// Search-as-you-type for the deputies search box. Fetches a server-rendered HTML
// fragment of suggestions (best matches first) and shows it as an ARIA listbox.
// Keyboard: ↓/↑ move, Enter opens the highlighted deputy (or submits the form
// when nothing is highlighted), Esc closes.
export default class extends Controller {
  static targets = ["input", "list", "option"]
  static values = { url: String, minLength: { type: Number, default: 2 }, delay: { type: Number, default: 150 } }

  activeIndex = -1

  connect() {
    this.session = new SearchSession()
    this.submitted = this.submitted.bind(this)
    this.element.addEventListener("submit", this.submitted)
  }

  disconnect() {
    this.element.removeEventListener("submit", this.submitted)
    this.stopSearching()
  }

  stopSearching() {
    clearTimeout(this.timer)
    this.abortController?.abort()
  }

  search() {
    clearTimeout(this.timer)
    const query = this.inputTarget.value.trim()
    if (query.length < this.minLengthValue) {
      this.report("abandoned")
      return this.close()
    }
    this.timer = setTimeout(() => this.fetchSuggestions(query), this.delayValue)
  }

  async fetchSuggestions(query) {
    this.abortController?.abort()
    this.abortController = new AbortController()
    try {
      const url = new URL(this.urlValue, window.location.origin) // may already carry ?locale=
      url.searchParams.set("q", query)
      const response = await fetch(url, {
        headers: { Accept: "text/html" },
        signal: this.abortController.signal
      })
      if (!response.ok) return this.close()
      // Server-rendered with escaped output (ERB), so safe to inject.
      this.listTarget.innerHTML = await response.text()
      this.activeIndex = -1
      this.open()
      if (document.activeElement === this.inputTarget) this.session.shown(this.optionTargets.length)
    } catch (error) {
      if (error.name !== "AbortError") this.close()
    }
  }

  keydown(event) {
    if (this.listTarget.hidden) return
    switch (event.key) {
      case "ArrowDown":
        event.preventDefault()
        this.move(1)
        break
      case "ArrowUp":
        event.preventDefault()
        this.move(-1)
        break
      case "Enter":
        if (this.activeIndex >= 0) {
          event.preventDefault()
          this.optionTargets[this.activeIndex]?.click()
        }
        break
      case "Escape":
        this.close()
        break
    }
  }

  highlight(event) {
    this.select(this.optionTargets.indexOf(event.currentTarget))
  }

  move(step) {
    const count = this.optionTargets.length
    if (count === 0) return
    // Cycles through "nothing highlighted" (-1) and each option (0..count-1).
    const position = this.activeIndex + 1
    this.select(((position + step + (count + 1)) % (count + 1)) - 1)
  }

  select(index) {
    this.activeIndex = index
    this.optionTargets.forEach((option, i) => option.setAttribute("aria-selected", String(i === index)))
    const active = this.optionTargets[index]
    if (active) {
      this.inputTarget.setAttribute("aria-activedescendant", active.id)
      active.scrollIntoView({ block: "nearest" })
    } else {
      this.inputTarget.removeAttribute("aria-activedescendant")
    }
  }

  // Used by the state/party selects: re-run the search with the new filter.
  submit() {
    this.element.requestSubmit()
  }

  open() {
    this.listTarget.hidden = false
    this.inputTarget.setAttribute("aria-expanded", "true")
  }

  close() {
    this.listTarget.hidden = true
    this.inputTarget.setAttribute("aria-expanded", "false")
    this.inputTarget.removeAttribute("aria-activedescendant")
    this.activeIndex = -1
  }

  // Pressing the mouse on the list must not take focus from the input: the blur would close the list
  // (closeSoon) while the button is still down, and a click held longer than that delay did nothing.
  keepFocus(event) {
    event.preventDefault()
  }

  // Closes when focus leaves the input (Tab, clicking elsewhere). Delayed so keyboard activation of
  // an option still registers. Leaving the form altogether gives the search up (switching windows does not: the
  // input stays the active element).
  closeSoon(event) {
    const stillInForm = this.element.contains(event.relatedTarget)
    setTimeout(() => {
      this.close()
      if (!stillInForm && document.activeElement !== this.inputTarget) this.report("abandoned")
    }, 150)
  }

  // A suggestion was opened (click, or Enter on the highlighted one).
  choose(event) {
    this.stopSearching()
    this.report("selected", {
      deputy_id: event.params.deputyId,
      position: this.optionTargets.indexOf(event.currentTarget) + 1
    })
  }

  submitted() {
    this.stopSearching()
    const query = this.inputTarget.value.trim()
    this.report("submitted", { typed: query !== "" && query !== this.inputTarget.defaultValue.trim() })
  }

  // Only how the search ended, never what was typed.
  report(outcome, details) {
    const params = this.session.finish(outcome, details)
    if (params) track("deputy_search", params)
  }
}
