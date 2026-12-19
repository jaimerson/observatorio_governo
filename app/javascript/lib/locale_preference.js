// Remembering the chosen language in localStorage. Pure functions: no DOM, and the
// storage object is passed in, so they run under Node (spec/javascript).

export const STORAGE_KEY = "locale"

// The stored locale if it is one we support, else null. Storage can throw (private
// mode, blocked cookies), which just means "no preference".
export function readPreference(storage, supported) {
  try {
    const value = storage.getItem(STORAGE_KEY)
    return supported.includes(value) ? value : null
  } catch {
    return null
  }
}

export function savePreference(storage, locale, supported) {
  if (!supported.includes(locale)) return false
  try {
    storage.setItem(STORAGE_KEY, locale)
    return true
  } catch {
    return false
  }
}

// Where to go to show the page in the preferred language, or null to stay put. An
// explicit ?locale= in the URL always wins (that is what the switcher's links use).
export function redirectUrl({ href, preferred, current, supported }) {
  if (!preferred || !supported.includes(preferred) || preferred === current) return null
  const url = new URL(href)
  if (url.searchParams.has("locale")) return null
  url.searchParams.set("locale", preferred)
  return url.toString()
}
