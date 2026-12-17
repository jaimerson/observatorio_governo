import { Controller } from "@hotwired/stimulus"
import { CloudSimulation } from "lib/cloud_simulation"

// Brings the home page's photo cloud to life. The server renders the photos at random,
// non-overlapping positions (what no-JS and reduced-motion users keep seeing); this
// takes over from there: gravity pulls the photos toward the center, they collide and
// the whole cluster slowly sloshes. All the physics is in lib/cloud_simulation.js.
//
// Connect to the <svg>; each photo is a target <g> with data-x / data-y / data-r.
export default class extends Controller {
  static targets = ["bubble"]

  connect() {
    this.reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)")
    if (this.reducedMotion.matches || this.bubbleTargets.length === 0) return

    const box = this.element.viewBox.baseVal
    this.simulation = new CloudSimulation(
      this.bubbleTargets.map(el => ({ x: Number(el.dataset.x), y: Number(el.dataset.y), r: Number(el.dataset.r) })),
      { width: box.width, height: box.height }
    )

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
      this.bubbleTargets[i].setAttribute("transform", `translate(${body.x.toFixed(1)} ${body.y.toFixed(1)})`)
    })
  }
}
