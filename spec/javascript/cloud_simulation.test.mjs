// Run with: node --test spec/javascript/*.test.mjs   (also run by spec/javascript_spec.rb)
import { test } from "node:test"
import assert from "node:assert/strict"
import { CloudSimulation } from "../../app/javascript/lib/cloud_simulation.js"

const W = 1200
const H = 560

// Small deterministic PRNG, so every run sees the same world.
function seeded(seed) {
  let a = seed
  return () => {
    a |= 0; a = (a + 0x6D2B79F5) | 0
    let t = Math.imul(a ^ (a >>> 15), 1 | a)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}

// Scattered, non-overlapping circles like the server renders (36 of mixed sizes).
function scatter(random, count = 36) {
  const radii = [30, 38, 46, 56, 68]
  const bodies = []
  while (bodies.length < count) {
    const r = radii[Math.floor(random() * radii.length)]
    for (let tries = 0; tries < 80; tries++) {
      const x = r + random() * (W - 2 * r)
      const y = r + random() * (H - 2 * r)
      if (bodies.every(b => Math.hypot(b.x - x, b.y - y) >= b.r + r + 8)) { bodies.push({ x, y, r }); break }
    }
    if (bodies.length < count && radii.length === 0) break
  }
  return bodies
}

const run = (sim, seconds, fps = 60) => { for (let i = 0; i < seconds * fps; i++) sim.step(1 / fps) }

test("plays at half speed by default", () => {
  assert.equal(new CloudSimulation([], { width: W, height: H }).speed, 0.5)
})

test("half speed is the same motion at half the pace", () => {
  // One circle falling in, so the path is smooth and comparable (no collisions to amplify differences).
  const lone = speed => new CloudSimulation([{ x: 100, y: 280, r: 30 }], {
    width: W, height: H, speed, swirl: 0, wander: { x: 0, y: 0 }, random: () => 0.5
  })
  const normal = lone(1), half = lone(0.5)

  run(normal, 4)
  run(half, 8) // twice the real time

  assert.ok(Math.abs(normal.bodies[0].x - half.bodies[0].x) < 3, `${normal.bodies[0].x} vs ${half.bodies[0].x}`)
  assert.ok(Math.abs(normal.bodies[0].y - half.bodies[0].y) < 3)
})

test("on-screen speed is halved at half speed", () => {
  const peak = (speed, seconds) => {
    const sim = new CloudSimulation(scatter(seeded(31)), { width: W, height: H, speed, random: seeded(32) })
    let top = 0
    for (let i = 0; i < seconds * 60; i++) { sim.step(1 / 60); top = Math.max(top, sim.meanSpeed()) }
    return top
  }

  const ratio = peak(0.5, 30) / peak(1, 15)

  assert.ok(ratio > 0.4 && ratio < 0.6, `ratio ${ratio}`)
})

test("gravity pulls the cloud toward the center", () => {
  const sim = new CloudSimulation(scatter(seeded(1)), { width: W, height: H, speed: 1, random: seeded(2), wander: { x: 0, y: 0 } })
  const before = sim.meanDistanceFromCenter()

  run(sim, 15)

  assert.ok(sim.meanDistanceFromCenter() < before * 0.75, `${sim.meanDistanceFromCenter()} should be well under ${before}`)
})

test("circles collide instead of passing through each other", () => {
  const sim = new CloudSimulation(scatter(seeded(3)), { width: W, height: H, speed: 1, random: seeded(4) })
  let deepest = 0

  for (let i = 0; i < 20 * 60; i++) {
    sim.step(1 / 60)
    deepest = Math.max(deepest, sim.maxOverlap())
  }

  assert.ok(deepest < 6, `deepest overlap ${deepest} should stay tiny`)
})

test("everything stays on the canvas", () => {
  const sim = new CloudSimulation(scatter(seeded(5)), { width: W, height: H, speed: 1, random: seeded(6) })

  for (let i = 0; i < 15 * 60; i++) {
    sim.step(1 / 60)
    for (const b of sim.bodies) {
      assert.ok(Number.isFinite(b.x) && Number.isFinite(b.y), "positions stay finite")
      assert.ok(b.x - b.r >= -1e-6 && b.x + b.r <= W + 1e-6 && b.y - b.r >= -1e-6 && b.y + b.r <= H + 1e-6, "inside the canvas")
    }
  }
})

test("moves gently at first, then eases into an almost-still rest", () => {
  for (const seed of [1, 2, 3, 4, 5, 6, 7, 8]) {
    const sim = new CloudSimulation(scatter(seeded(seed)), { width: W, height: H, speed: 1, random: seeded(seed + 100) })
    let peak = 0
    for (let i = 0; i < 15 * 60; i++) { sim.step(1 / 60); peak = Math.max(peak, sim.meanSpeed()) }

    run(sim, 45) // 60s in
    let total = 0, samples = 0
    for (let i = 0; i < 10 * 60; i++) { sim.step(1 / 60); if (i % 6 === 0) { total += sim.meanSpeed(); samples++ } }
    const settled = total / samples // average over a 10s window; single instants can spike when a jam relaxes

    assert.ok(peak > 8, `seed ${seed}: it should visibly move at first (peak ${peak})`)
    assert.ok(peak < 45, `seed ${seed}: but gently (peak ${peak})`)
    assert.ok(settled < 2, `seed ${seed}: it should be almost still after a minute (${settled})`)
    assert.ok(settled > 0.02, `seed ${seed}: but not dead (${settled})`)
  }
})

test("never freezes completely: a faint stir remains", () => {
  const sim = new CloudSimulation(scatter(seeded(21)), { width: W, height: H, speed: 1, random: seeded(22) })
  run(sim, 60)
  const before = sim.bodies.map(({ x, y }) => [x, y])

  run(sim, 10)

  const moved = sim.bodies.reduce((sum, b, i) => sum + Math.hypot(b.x - before[i][0], b.y - before[i][1]), 0)
  assert.ok(moved > 0, "something still moves")
  assert.ok(moved / sim.bodies.length < 5, "but by a few units at most in 10 seconds")
})

test("the center of gravity drifts gently at first, then holds almost still, never near an edge", () => {
  const sim = new CloudSimulation([], { width: W, height: H, speed: 1 })
  const early = { xs: [], ys: [] }, late = { xs: [], ys: [] }

  for (let i = 0; i < 120 * 60; i++) {
    sim.step(1 / 60)
    const t = sim.attractor()
    const bucket = i < 20 * 60 ? early : i > 90 * 60 ? late : null
    bucket?.xs.push(t.x); bucket?.ys.push(t.y)
  }

  const range = (values) => Math.max(...values) - Math.min(...values)
  assert.ok(range(early.xs) > 40, "it moves at first")
  assert.ok(range(late.xs) < 20 && range(late.ys) < 8, "and barely moves later")
  assert.ok(Math.min(...early.xs) > 400 && Math.max(...early.xs) < W - 400, "staying well inside the canvas")
})

test("a head-on collision conserves momentum and bounces by the restitution", () => {
  const sim = new CloudSimulation([{ x: 400, y: 280, r: 40 }, { x: 480, y: 280, r: 40 }], {
    width: W, height: H, speed: 1, gravity: 0, swirl: 0, drag: 0, restitution: 0.5, gap: 0, substeps: 1, random: () => 0.5
  })
  const [a, b] = sim.bodies
  a.vx = 100; b.vx = -100
  const momentum = a.m * a.vx + b.m * b.vx

  for (let i = 0; i < 20; i++) sim.step(1 / 120)

  assert.ok(Math.abs(a.m * a.vx + b.m * b.vx - momentum) < 1e-6, "momentum conserved")
  assert.ok(a.vx < 0 && b.vx > 0, "they bounced apart")
  assert.ok(Math.abs((b.vx - a.vx) - 0.5 * 200) < 1e-6, "separation speed = restitution * approach speed")
})

test("a heavier circle is pushed less than a light one", () => {
  const sim = new CloudSimulation([{ x: 400, y: 280, r: 68 }, { x: 495, y: 280, r: 30 }], {
    width: W, height: H, speed: 1, gravity: 0, swirl: 0, drag: 0, gap: 0, substeps: 1, random: () => 0.5
  })
  const [big, small] = sim.bodies
  const [bx, sx] = [big.x, small.x]

  sim.step(1 / 60)

  assert.ok(Math.abs(big.x - bx) < Math.abs(small.x - sx), "the small one moved more")
})

test("is deterministic for the same inputs", () => {
  const make = () => new CloudSimulation(scatter(seeded(11)), { width: W, height: H, speed: 1, random: seeded(12) })
  const a = make(), b = make()

  run(a, 3); run(b, 3)

  assert.deepEqual(a.bodies.map(({ x, y }) => [x, y]), b.bodies.map(({ x, y }) => [x, y]))
})

test("survives a stalled frame (huge dt) and bad input", () => {
  const sim = new CloudSimulation(scatter(seeded(13)), { width: W, height: H, speed: 1, random: seeded(14) })

  sim.step(5)       // tab was hidden for 5 seconds
  sim.step(-1)
  sim.step(0)
  sim.step(NaN)

  assert.ok(sim.bodies.every(b => Number.isFinite(b.x) && Number.isFinite(b.y)))
  assert.ok(sim.maxOverlap() < 10)
})

test("handles no bodies and a single body", () => {
  const empty = new CloudSimulation([], { width: W, height: H, speed: 1 })
  empty.step(1 / 60)
  assert.equal(empty.meanSpeed(), 0)

  const solo = new CloudSimulation([{ x: 100, y: 100, r: 40 }], { width: W, height: H, speed: 1, random: () => 0.5 })
  const start = solo.meanDistanceFromCenter() // ~530 from the center
  run(solo, 25)
  assert.ok(solo.meanDistanceFromCenter() < start / 2, "a lone circle is drawn in toward the middle")
})
