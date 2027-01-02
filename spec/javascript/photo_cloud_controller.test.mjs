// Tests the Stimulus controller's wiring without a browser: Stimulus is replaced by a
// tiny stub (module resolution hook below) and the browser APIs it touches are faked.
import { test, beforeEach } from "node:test"
import assert from "node:assert/strict"
import { register } from "node:module"
import { pathToFileURL } from "node:url"
import path from "node:path"

const root = path.resolve(import.meta.dirname, "../..")
const simulationUrl = pathToFileURL(path.join(root, "app/javascript/lib/cloud_simulation.js")).href
const layoutUrl = pathToFileURL(path.join(root, "app/javascript/lib/cloud_layout.js")).href
const stimulusStub = `
  export class Controller {
    get photosValue() { return this.element.photos }
    get fallbackValue() { return "/assets/person.svg" }
  }`
register("data:text/javascript," + encodeURIComponent(`
  export async function resolve(specifier, context, next) {
    if (specifier === "@hotwired/stimulus") {
      return { url: "data:text/javascript," + encodeURIComponent(${JSON.stringify(stimulusStub)}), shortCircuit: true }
    }
    if (specifier === "lib/cloud_simulation") return { url: ${JSON.stringify(simulationUrl)}, shortCircuit: true }
    if (specifier === "lib/cloud_layout") return { url: ${JSON.stringify(layoutUrl)}, shortCircuit: true }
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
  globalThis.document = { createElementNS: (_, tag) => fakeNode(tag) }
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

function fakeNode(tag) {
  return {
    tag, attributes: {}, children: [],
    setAttribute(name, value) { this.attributes[name] = String(value) },
    append(...nodes) { this.children.push(...nodes) },
    listeners: {},
    addEventListener(name, fn) { this.listeners[name] = fn }
  }
}

const PHOTOS = Array.from({ length: 12 }, (_, i) => `https://x.test/${i}.jpg`)

function build(photos = PHOTOS) {
  const controller = new PhotoCloudController()
  controller.element = {
    viewBox: { baseVal: { width: 1200, height: 560 } }, photos, children: [],
    replaceChildren(...nodes) { this.children = nodes }
  }
  return controller
}

const transform = group => group.attributes.transform
const position = group => transform(group).match(/-?[\d.]+/g).map(Number)

const runFrame = (time) => { const fn = frames.shift(); fn(time) }

test("builds a clipped, ringed image per photo from the photo URLs", () => {
  const controller = build()
  controller.connect()

  const groups = controller.element.children
  assert.ok(groups.length > 6 && groups.length <= PHOTOS.length, `${groups.length} photos laid out`)
  groups.forEach((group, i) => {
    assert.equal(group.tag, "g")
    assert.deepEqual(group.children.map(n => n.tag), ["clipPath", "image", "circle"])
    const image = group.children[1]
    assert.equal(image.attributes.href, PHOTOS[i])
    assert.equal(image.attributes["clip-path"], `url(#${group.children[0].attributes.id})`)
    assert.equal(image.attributes.width, String(2 * Number(group.children[2].attributes.r)))
  })
})

test("draws the person icon in place of a photo that fails to load", () => {
  const controller = build()
  controller.connect()
  const image = controller.element.children[0].children[1]

  image.listeners.error()

  assert.equal(image.attributes.href, "/assets/person.svg")
})

test("never draws a photo whose URL isn't http(s)", () => {
  const controller = build(["javascript:alert(1)", "data:image/svg+xml,x", "https://x.test/ok.jpg"])
  controller.connect()

  const hrefs = controller.element.children.map(g => g.children[1].attributes.href)
  assert.deepEqual(hrefs, ["https://x.test/ok.jpg"])
})

test("starts animating on connect and moves every photo each frame", () => {
  const controller = build()
  controller.connect()
  assert.equal(frames.length, 1, "a frame is scheduled")
  const before = controller.element.children.map(transform)

  const start = performance.now()
  for (let i = 1; i <= 30; i++) runFrame(start + i * 16) // a handful of frames: a single one moves less than a unit

  assert.equal(frames.length, 1, "and the next frame is scheduled")
  const after = controller.element.children.map(transform)
  assert.ok(after.every(t => /^translate\(-?[\d.]+ -?[\d.]+\)$/.test(t)), after.join(" | "))
  assert.notDeepEqual(after, before, "the photos moved")
})

test("photos fall toward the center over time", () => {
  const controller = build()
  controller.connect()
  const distance = group => { const [x, y] = position(group); return Math.hypot(x - 600, y - 280) }
  const before = controller.element.children.map(distance)
  const start = performance.now()

  for (let i = 1; i <= 600; i++) runFrame(start + i * 16)

  const mean = list => list.reduce((s, v) => s + v, 0) / list.length
  assert.ok(mean(controller.element.children.map(distance)) < mean(before), "closer to the center on average")
})

test("reduced motion: the static layout is drawn, nothing animates", () => {
  motion.matches = true
  const controller = build()

  controller.connect()

  assert.equal(frames.length, 0)
  assert.equal(observers.length, 0)
  assert.ok(controller.element.children.length > 6, "photos are still laid out")
})

test("does nothing without photos", () => {
  const controller = build([])

  controller.connect()

  assert.equal(frames.length, 0)
  assert.equal(observers.length, 0)
  assert.deepEqual(controller.element.children, [])
})

test("reconnecting (Turbo cache restore) replaces the old photos instead of duplicating them", () => {
  const controller = build()
  controller.connect()

  controller.disconnect()
  controller.connect()

  assert.ok(controller.element.children.length <= PHOTOS.length, "not doubled")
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
