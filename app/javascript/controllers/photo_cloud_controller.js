import { Controller } from "@hotwired/stimulus"
import { CloudSimulation } from "lib/cloud_simulation"
import { layoutCircles, isHttpUrl } from "lib/cloud_layout"

// The home page's photo cloud. The server only supplies photo URLs (the `photos`
// value); everything visual happens here: lib/cloud_layout.js picks sizes and
// non-overlapping spots, this builds the SVG, and lib/cloud_simulation.js animates it
// (gravity pulls the photos together, they collide, then it settles). People who
// prefer reduced motion get the static layout.
//
// Connect to the <svg>; its viewBox is the canvas.
const SVG_NS = "http://www.w3.org/2000/svg"

export default class extends Controller {
  static values = { photos: Array, fallback: String }

  connect() {
    this.reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)")
    const box = this.element.viewBox.baseVal
    const photos = this.photosValue.filter(isHttpUrl)
    const circles = layoutCircles(photos.length, { width: box.width, height: box.height })

    this.bubbles = circles.map((circle, i) => this.buildBubble(photos[i], circle, i))
    this.element.replaceChildren(...this.bubbles) // also clears what a Turbo cache restore left behind
    if (this.reducedMotion.matches || this.bubbles.length === 0) return

    this.simulation = new CloudSimulation(circles, { width: box.width, height: box.height })

    // Don't burn battery animating something nobody can see.
    this.observer = new IntersectionObserver(entries => (entries.at(-1).isIntersecting ? this.start() : this.stop()))
    this.observer.observe(this.element)

    this.onMotionPreferenceChange = () => (this.reducedMotion.matches ? this.stop() : this.start())
    this.reducedMotion.addEventListener("change", this.onMotionPreferenceChange)

    this.start()
  }

  disconnect() {
    this.stop()
    this.observer?.disconnect()
    this.reducedMotion?.removeEventListener("change", this.onMotionPreferenceChange)
    this.simulation = null
  }

  // <g transform><clipPath/><image/><circle ring/></g> for one photo.
  buildBubble(url, { x, y, r }, index) {
    const clipId = `cloud-clip-${index}`
    const group = this.node("g", { transform: `translate(${x} ${y})` })
    const clip = this.node("clipPath", { id: clipId })
    clip.append(this.node("circle", { r }))
    const image = this.node("image", {
      href: url, x: -r, y: -r, width: 2 * r, height: 2 * r, preserveAspectRatio: "xMidYMin slice",
      "clip-path": `url(#${clipId})`, decoding: "async", referrerpolicy: "no-referrer"
    })
    image.addEventListener("error", () => image.setAttribute("href", this.fallbackValue), { once: true })
    group.append(
      clip,
      image,
      this.node("circle", { r, fill: "none", stroke: "white", "stroke-width": 4 })
    )
    return group
  }

  node(tag, attributes) {
    const element = document.createElementNS(SVG_NS, tag)
    for (const [name, value] of Object.entries(attributes)) element.setAttribute(name, value)
    return element
  }

  start() {
    if (!this.simulation || this.frame) return
    this.last = performance.now()
    this.frame = requestAnimationFrame(now => this.tick(now))
  }

  stop() {
    if (this.frame) cancelAnimationFrame(this.frame)
    this.frame = null
  }

  tick(now) {
    this.simulation.step((now - this.last) / 1000)
    this.last = now
    this.render()
    this.frame = requestAnimationFrame(next => this.tick(next))
  }

  render() {
    this.simulation.bodies.forEach((body, i) => {
      this.bubbles[i].setAttribute("transform", `translate(${body.x.toFixed(1)} ${body.y.toFixed(1)})`)
    })
  }
}
