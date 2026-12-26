import { Controller } from "@hotwired/stimulus"
import { analyticsCookieNames, cookieDomains, pageLocation, pageReferrer } from "lib/analytics"

const SCRIPT_URL = "https://www.googletagmanager.com/gtag/js"
const COOKIE_SECONDS = 365 * 24 * 60 * 60

// Google Analytics, only with consent (docs/analytics.md). The layout renders this element on every page when
// analytics is configured, saying whether this visitor accepted it: with consent it loads gtag.js and counts the
// page view; without, nothing is requested, anything already loaded is switched off and its cookies are removed.
export default class extends Controller {
  static values = { id: String, consented: Boolean }

  connect() {
    // Turbo shows a cached copy before the real page: wait for the real one.
    if (document.documentElement.hasAttribute("data-turbo-preview")) return

    this.consentedValue ? this.track() : this.stop()
  }

  track() {
    window[`ga-disable-${this.idValue}`] = false
    const location = pageLocation(window.location.href)
    const page = {
      page_location: location,
      page_referrer: window.analyticsPreviousPage ?? pageReferrer(document.referrer, window.location.origin),
      page_title: document.title
    }
    window.analyticsPreviousPage = location

    if (window.gtag) {
      window.gtag("set", page)
    } else {
      this.load(page)
    }
    window.gtag("event", "page_view", page)
  }

  load(page) {
    window.dataLayer = window.dataLayer || []
    // gtag.js reads the `arguments` objects themselves, not arrays.
    window.gtag = function () { window.dataLayer.push(arguments) }
    window.gtag("js", new Date())
    // Set before configuring, so that nothing Google sends on its own carries the full address.
    window.gtag("set", page)
    window.gtag("config", this.idValue, {
      send_page_view: false,
      allow_google_signals: false,
      allow_ad_personalization_signals: false,
      cookie_expires: COOKIE_SECONDS,
      cookie_update: false
    })

    const script = document.createElement("script")
    script.async = true
    script.src = `${SCRIPT_URL}?id=${encodeURIComponent(this.idValue)}`
    document.head.append(script)
  }

  stop() {
    window[`ga-disable-${this.idValue}`] = true
    for (const name of analyticsCookieNames(document.cookie)) {
      for (const domain of cookieDomains(window.location.hostname)) {
        document.cookie = `${name}=; Max-Age=0; path=/${domain && `; domain=${domain}`}`
      }
    }
  }
}
