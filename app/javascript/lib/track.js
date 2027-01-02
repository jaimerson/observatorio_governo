// Sends an event to Google Analytics. gtag only exists once the visitor has accepted analytics (and gtag.js drops
// everything if they withdraw), so without consent this does nothing. Never pass personal data or anything typed
// by the visitor (docs/analytics.md).
export function track(name, params = {}) {
  globalThis.gtag?.("event", name, params)
}
