// Tests the Stimulus controller's wiring without a browser: Stimulus is replaced by a
// tiny stub (module resolution hook below) and the browser APIs it touches are faked.
import { test, beforeEach } from "node:test"
import assert from "node:assert/strict"
import { register } from "node:module"
import { pathToFileURL } from "node:url"
import path from "node:path"

const root = path.resolve(import.meta.dirname, "../..")
const simulationUrl = pathToFileURL(path.join(root, "app/javascript/lib/cloud_simulation.js")).href
const stimulusStub = `
  export class Controller {
    get bubbleTargets() { return this.element.bubbles }
  }`
register("data:text/javascript," + encodeURIComponent(`
  export async function resolve(specifier, context, next) {
    if (specifier === "@hotwired/stimulus") {
      return { url: "data:text/javascript," + encodeURIComponent(${JSON.stringify(stimulusStub)}), shortCircuit: true }
    }
    if (specifier === "lib/cloud_simulation") return { url: ${JSON.stringify(simulationUrl)}, shortCircuit: true }
    return next(specifier, context)
  }`))

// --- fake browser ---------------------------------------------------------
let frames, cancelled, observers, motion

beforeEach(() => {
  frames = []
  cancelled = []
  observers = []
  motion = { matches: false, listeners: new Set(), addEventListener(_, fn) { this.listeners.add(fn) }, removeEventListener(_, fn) { this.listeners.delete(fn) } }
  globalThis.window = { matchMedia: () => motion }
  globalThis.requestAnimationFrame = fn => { frames.push(fn); return frames.length }
  globalThis.cancelAnimationFrame = id => cancelled.push(id)
  globalThis.IntersectionObserver = class {
    constructor(callback) { this.callback = callback; this.observed = []; observers.push(this) }
    observe(el) { this.observed.push(el) }
    disconnect() { this.disconnected = true }
    emit(isIntersecting) { this.callback([{ isIntersecting }]) }
  }
})

const { default: PhotoCloudController } = await import(pathToFileURL(path.join(root, "app/javascript/controllers/photo_cloud_controller.js")).href)

function bubble(x, y, r) {
  return { dataset: { x: String(x), y: String(y), r: String(r) }, attributes: {}, setAttribute(name, value) { this.attributes[name] = value } }
}

function build(bubbles = [bubble(100, 100, 40), bubble(1100, 500, 60), bubble(600, 50, 30)]) {
  const controller = new PhotoCloudController()
  controller.element = { viewBox: { baseVal: { width: 1200, height: 560 } }, bubbles }
  return controller
}

const runFrame = (time) => { const fn = frames.shift(); fn(time) }

test("starts animating on connect and moves every photo each frame", () => {
  const controller = build()
  controller.connect()
  assert.equal(frames.length, 1, "a frame is scheduled")

  runFrame(performance.now() + 16)

  const transforms = controller.element.bubbles.map(b => b.attributes.transform)
  assert.ok(transforms.every(t => /^translate\(-?[\d.]+ -?[\d.]+\)$/.test(t)), transforms.join(" | "))
  assert.equal(frames.length, 1, "and the next frame is scheduled")

  const start = performance.now()
  for (let i = 1; i <= 30; i++) runFrame(start + i * 16) // a handful of frames: a single one moves less than a unit
  assert.notEqual(controller.element.bubbles[0].attributes.transform, "translate(100.0 100.0)", "the first photo moved from its starting spot")
})

test("photos fall toward the center over time", () => {
  const controller = build()
  controller.connect()
  const start = performance.now()

  for (let i = 1; i <= 120; i++) runFrame(start + i * 16)

  const [x, y] = controller.element.bubbles[0].attributes.transform.match(/-?[\d.]+/g).map(Number)
  assert.ok(Math.hypot(x - 600, y - 280) < Math.hypot(100 - 600, 100 - 280), "closer to the center than where it started")
})

test("does nothing for people who prefer reduced motion", () => {
  motion.matches = true
  const controller = build()

  controller.connect()

  assert.equal(frames.length, 0)
  assert.ok(controller.element.bubbles.every(b => !b.attributes.transform), "photos stay where the server put them")
})

test("does nothing without photos", () => {
  const controller = build([])

  controller.connect()

  assert.equal(frames.length, 0)
  assert.equal(observers.length, 0)
})

test("pauses while off-screen and resumes when visible again", () => {
  const controller = build()
  controller.connect()
  assert.equal(observers[0].observed[0], controller.element)

  observers[0].emit(false)
  assert.equal(cancelled.length, 1, "the pending frame is cancelled")

  observers[0].emit(true)
  assert.equal(frames.length, 2, "a new frame is scheduled")
  observers[0].emit(true)
  assert.equal(frames.length, 2, "and starting twice doesn't double the loop")
})

test("stops and cleans up on disconnect", () => {
  const controller = build()
  controller.connect()

  controller.disconnect()

  assert.equal(cancelled.length, 1)
  assert.ok(observers[0].disconnected)
  assert.equal(motion.listeners.size, 0)
})

test("stops if the person turns on reduced motion while it runs", () => {
  const controller = build()
  controller.connect()

  motion.matches = true
  motion.listeners.forEach(fn => fn())

  assert.equal(cancelled.length, 1)
})
