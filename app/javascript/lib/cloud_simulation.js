// Physics for the home page's photo cloud: circles pulled toward a center by gravity,
// colliding elastically with each other and with the edges of the canvas. At first the
// center of gravity drifts along a slow loop and a gentle swirl is added, so the cluster
// sloshes; both fade over time (see `calmTime`), easing it to an almost-still rest
// that keeps a faint stir instead of freezing dead.
//
// Pure math, no DOM: the Stimulus controller drives it and draws the result, and it
// is unit-tested with plain Node (spec/javascript). Units are SVG user units, seconds.
export class CloudSimulation {
  // bodies: [{ x, y, r }] (initial position and radius of each circle)
  constructor(bodies, {
    width, height,
    speed = 0.5,        // playback speed: 1 is "real" simulated time, 0.5 plays everything at half speed
    gravity = 50,       // acceleration toward the center, units/s² (a gentle pull)
    softening = 60,     // distance over which gravity fades in, so the center doesn't jitter
    swirl = 8,          // tangential acceleration, units/s² (a faint churn, fades with time)
    wander = { x: 60, y: 20 },    // how far the center of gravity drifts at first, in units
    wanderPeriods = [ 13, 9 ],   // seconds per drift loop, horizontally and vertically
    calmTime = 15,      // seconds for the swirl and drift to fade by ~63% (their time constant)
    calmFloor = 0.1,    // ...down to this fraction of their initial strength, never to zero
    drag = 1.4,         // fraction of velocity lost per second
    restitution = 0.45, // bounciness of collisions (1 = perfectly elastic)
    gap = 2,            // preferred space between circles
    substeps = 3,       // physics steps per frame, for stability
    maxSpeed = 900,
    random = Math.random
  }) {
    this.width = width
    this.height = height
    this.centerX = width / 2
    this.centerY = height / 2
    Object.assign(this, { speed, gravity, softening, swirl, wander, wanderPeriods, calmTime, calmFloor, drag, restitution, gap, substeps, maxSpeed })
    this.time = 0
    this.bodies = bodies.map(({ x, y, r }) => ({
      x, y, r,
      m: r * r, // mass grows with area
      vx: (random() - 0.5) * 40, // a nudge, so a perfectly symmetric start still breaks apart
      vy: (random() - 0.5) * 40
    }))
  }

  // Advances the world by `dt` real seconds, played at `speed` (clamped, so a stalled
  // tab can't explode it). Slowing time slows everything alike: the fall, the collisions
  // and the settling.
  step(dt) {
    if (!(dt > 0)) return // zero, negative or NaN: nothing to do (and never poison the state)
    const h = Math.min(dt * this.speed, 1 / 30) / this.substeps
    for (let i = 0; i < this.substeps; i++) {
      this.time += h
      this.#integrate(h)
      this.#collide()
      this.#bounce()
    }
  }

  kineticEnergy() {
    return this.bodies.reduce((sum, b) => sum + 0.5 * b.m * (b.vx * b.vx + b.vy * b.vy), 0)
  }

  // Average on-screen speed in units per real second (simulation velocity times `speed`).
  meanSpeed() {
    if (this.bodies.length === 0) return 0
    return (this.bodies.reduce((s, b) => s + Math.hypot(b.vx, b.vy), 0) / this.bodies.length) * this.speed
  }

  meanDistanceFromCenter() {
    return this.bodies.length === 0 ? 0 : this.bodies.reduce((s, b) => s + Math.hypot(b.x - this.centerX, b.y - this.centerY), 0) / this.bodies.length
  }

  // Deepest overlap between any two circles (0 if none touch).
  maxOverlap() {
    let deepest = 0
    for (let i = 0; i < this.bodies.length; i++) {
      for (let j = i + 1; j < this.bodies.length; j++) {
        const a = this.bodies[i], b = this.bodies[j]
        deepest = Math.max(deepest, a.r + b.r - Math.hypot(b.x - a.x, b.y - a.y))
      }
    }
    return deepest
  }

  // 1 at the start, easing down to `calmFloor`: how much of the swirl and drift is left.
  calm() {
    return this.calmFloor + (1 - this.calmFloor) * Math.exp(-this.time / this.calmTime)
  }

  // Where gravity points right now: the canvas center, drifting along a slow loop
  // whose size fades with time.
  attractor() {
    const [px, py] = this.wanderPeriods
    const calm = this.calm()
    return {
      x: this.centerX + this.wander.x * calm * Math.sin((2 * Math.PI * this.time) / px),
      y: this.centerY + this.wander.y * calm * Math.cos((2 * Math.PI * this.time) / py)
    }
  }

  #integrate(h) {
    const decay = Math.exp(-this.drag * h)
    const target = this.attractor()
    const swirl = this.swirl * this.calm()
    for (const b of this.bodies) {
      const dx = target.x - b.x
      const dy = target.y - b.y
      const dist = Math.hypot(dx, dy)
      if (dist > 1e-6) {
        const pull = this.gravity * dist / (dist + this.softening) // fades to 0 at the center
        const turn = swirl * dist / (dist + this.softening)
        b.vx += ((dx / dist) * pull + (-dy / dist) * turn) * h
        b.vy += ((dy / dist) * pull + (dx / dist) * turn) * h
      }
      b.vx *= decay
      b.vy *= decay
      const speed = Math.hypot(b.vx, b.vy)
      if (speed > this.maxSpeed) {
        b.vx *= this.maxSpeed / speed
        b.vy *= this.maxSpeed / speed
      }
      b.x += b.vx * h
      b.y += b.vy * h
    }
  }

  // Circle-circle collisions: separate overlaps (lighter body moves more), then
  // exchange momentum along the contact normal.
  #collide() {
    const n = this.bodies.length
    for (let pass = 0; pass < 2; pass++) {
      for (let i = 0; i < n; i++) {
        for (let j = i + 1; j < n; j++) {
          const a = this.bodies[i], b = this.bodies[j]
          const dx = b.x - a.x
          const dy = b.y - a.y
          const reach = a.r + b.r + this.gap
          const dist2 = dx * dx + dy * dy
          if (dist2 >= reach * reach) continue

          const dist = Math.sqrt(dist2) || 1e-4
          const nx = dx / dist
          const ny = dy / dist
          const invA = 1 / a.m, invB = 1 / b.m, invSum = invA + invB

          const push = reach - dist
          a.x -= nx * push * invA / invSum
          a.y -= ny * push * invA / invSum
          b.x += nx * push * invB / invSum
          b.y += ny * push * invB / invSum

          const approach = (b.vx - a.vx) * nx + (b.vy - a.vy) * ny
          if (approach < 0) {
            const impulse = -(1 + this.restitution) * approach / invSum
            a.vx -= impulse * nx * invA
            a.vy -= impulse * ny * invA
            b.vx += impulse * nx * invB
            b.vy += impulse * ny * invB
          }
        }
      }
    }
  }

  // The canvas edges are walls.
  #bounce() {
    for (const b of this.bodies) {
      if (b.x < b.r) { b.x = b.r; b.vx = Math.abs(b.vx) * this.restitution }
      if (b.x > this.width - b.r) { b.x = this.width - b.r; b.vx = -Math.abs(b.vx) * this.restitution }
      if (b.y < b.r) { b.y = b.r; b.vy = Math.abs(b.vy) * this.restitution }
      if (b.y > this.height - b.r) { b.y = this.height - b.r; b.vy = -Math.abs(b.vy) * this.restitution }
    }
  }
}
