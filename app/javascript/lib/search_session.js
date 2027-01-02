// One search in the autocomplete, from the first suggestions to how it ended, so that each is counted once. Pure (no
// DOM), used by autocomplete_controller.js. finish() returns the event's parameters, or null if there is nothing to
// report.
export class SearchSession {
  #results = null

  // Suggestions are on screen: how many.
  shown(results) {
    this.#results = results
  }

  // outcome: "selected", "submitted" or "abandoned". A form can be submitted before any suggestion arrived, which is
  // only a search if something new was typed (not just a filter changed).
  finish(outcome, { typed = false, ...details } = {}) {
    const results = this.#results
    if (results === null && !(outcome === "submitted" && typed)) return null

    this.#results = null
    return { outcome, ...(results === null ? {} : { results }), ...details }
  }
}
