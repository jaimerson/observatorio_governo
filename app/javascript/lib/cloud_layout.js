// Where to put the photo cloud's circles. Pure functions: no DOM, so they run under
// Node (spec/javascript). How big and how many is a frontend decision (it might one
// day be a grid): the server only supplies photo URLs.

export const DEFAULT_RADII = [30, 38, 46, 56, 68]

// Scatters up to `count` circles of random sizes inside width x height without
// overlapping (at least `gap` apart), biggest first so the small ones fill the gaps.
// Circles that don't fit after `maxTries` attempts are dropped, so the result can be
// shorter than `count`. Returns [{ x, y, r }].
export function layoutCircles(count, { width, height, radii = DEFAULT_RADII, gap = 8, maxTries = 60, random = Math.random }) {
  const sizes = Array.from({ length: count }, () => radii[Math.floor(random() * radii.length)]).sort((a, b) => b - a)
  const placed = []

  for (const r of sizes) {
    if (width < 2 * r || height < 2 * r) continue
    for (let attempt = 0; attempt < maxTries; attempt++) {
      const x = r + random() * (width - 2 * r)
      const y = r + random() * (height - 2 * r)
      if (placed.every(c => Math.hypot(c.x - x, c.y - y) >= c.r + r + gap)) {
        placed.push({ x: Math.round(x * 10) / 10, y: Math.round(y * 10) / 10, r })
        break
      }
    }
  }
  return placed
}

// Only plain http(s) URLs may become an <image href>: the server already filters, this
// is the second line of defense in the browser.
export function isHttpUrl(value) {
  try {
    const url = new URL(String(value))
    return url.protocol === "https:" || url.protocol === "http:"
  } catch {
    return false
  }
}
