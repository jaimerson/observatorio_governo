import { test } from "node:test"
import assert from "node:assert/strict"
import { layoutCircles, isHttpUrl, DEFAULT_RADII } from "../../app/javascript/lib/cloud_layout.js"

function seeded(seed) {
  let a = seed
  return () => {
    a |= 0; a = (a + 0x6D2B79F5) | 0
    let t = Math.imul(a ^ (a >>> 15), 1 | a)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}
const W = 1200, H = 560

test("places circles inside the canvas without overlapping, gap included", () => {
  for (const seed of [1, 2, 3, 4, 5]) {
    const circles = layoutCircles(36, { width: W, height: H, gap: 8, random: seeded(seed) })

    assert.ok(circles.length > 20, `seed ${seed}: most circles fit (${circles.length})`)
    for (const c of circles) {
      assert.ok(c.x - c.r >= 0 && c.x + c.r <= W && c.y - c.r >= 0 && c.y + c.r <= H, "inside the canvas")
      assert.ok(DEFAULT_RADII.includes(c.r))
    }
    for (let i = 0; i < circles.length; i++) {
      for (let j = i + 1; j < circles.length; j++) {
        const gap = Math.hypot(circles[i].x - circles[j].x, circles[i].y - circles[j].y) - circles[i].r - circles[j].r
        assert.ok(gap >= 8 - 0.2, `seed ${seed}: circles ${i} and ${j} are ${gap} apart`) // positions are rounded to 0.1
      }
    }
  }
})

test("places the biggest circles first", () => {
  const radii = layoutCircles(30, { width: W, height: H, random: seeded(9) }).map(c => c.r)
  assert.deepEqual(radii, [...radii].sort((a, b) => b - a))
})

test("gives a different layout for a different random source, the same for the same", () => {
  const layout = seed => JSON.stringify(layoutCircles(20, { width: W, height: H, random: seeded(seed) }))
  assert.equal(layout(1), layout(1))
  assert.notEqual(layout(1), layout(2))
})

test("drops what doesn't fit instead of overlapping or looping forever", () => {
  const circles = layoutCircles(50, { width: 200, height: 200, radii: [60], random: seeded(3) })
  assert.ok(circles.length < 50)
  assert.ok(circles.length >= 1)
})

test("handles zero photos and a canvas too small for any circle", () => {
  assert.deepEqual(layoutCircles(0, { width: W, height: H }), [])
  assert.deepEqual(layoutCircles(5, { width: 50, height: 50, radii: [60] }), [])
})

test("only http(s) URLs pass isHttpUrl", () => {
  assert.equal(isHttpUrl("https://www.camara.leg.br/a.jpg"), true)
  assert.equal(isHttpUrl("http://x.test/a.jpg"), true)
  for (const bad of ["javascript:alert(1)", "data:image/svg+xml,x", "//x.test/a.jpg", "not a url", "", null, undefined, 42]) {
    assert.equal(isHttpUrl(bad), false, String(bad))
  }
})
