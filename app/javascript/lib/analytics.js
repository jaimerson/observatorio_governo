// What is safe to tell Google about a page. Pure functions (no DOM), used by analytics_controller.js.

// The address without its query string and fragment: searches and filters live there.
export function pageLocation(href) {
  const url = new URL(href)
  return url.origin + url.pathname
}

// Where the visitor came from: our own pages as above, other sites only by their origin.
export function pageReferrer(referrer, origin) {
  if (!referrer) return ""

  const url = new URL(referrer)
  return url.origin === origin ? url.origin + url.pathname : `${url.origin}/`
}

// Every Domain= an Analytics cookie may have been set with (it picks the widest one the browser allows).
// The empty string stands for a cookie set without one.
export function cookieDomains(hostname) {
  const labels = hostname.split(".")
  const parents = labels.slice(0, -1).map((_, index) => `.${labels.slice(index).join(".")}`)
  return ["", hostname, ...parents]
}

export function analyticsCookieNames(cookies) {
  return cookies.split(";").map((cookie) => cookie.split("=")[0].trim()).filter((name) => /^_ga($|_)/.test(name))
}
