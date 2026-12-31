import { test } from "node:test"
import assert from "node:assert/strict"
import { SearchSession } from "../../app/javascript/lib/search_session.js"
import { track } from "../../app/javascript/lib/track.js"

test("a search is reported once, with how it ended", () => {
  const session = new SearchSession()
  session.shown(3)

  assert.deepEqual(session.finish("selected", { deputy_id: 7, position: 2 }),
    { outcome: "selected", results: 3, deputy_id: 7, position: 2 })
  assert.equal(session.finish("abandoned"), null)
})

test("with no suggestions seen, only a newly typed search that is sent counts", () => {
  const session = new SearchSession()

  assert.equal(session.finish("abandoned"), null)
  assert.equal(session.finish("submitted", { typed: false }), null)
  assert.deepEqual(session.finish("submitted", { typed: true }), { outcome: "submitted" })
})

test("tracking does nothing until analytics is loaded", () => {
  assert.doesNotThrow(() => track("deputy_search"))
})
