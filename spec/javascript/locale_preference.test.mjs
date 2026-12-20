import { test } from "node:test"
import assert from "node:assert/strict"
import { STORAGE_KEY, readPreference, savePreference, redirectUrl } from "../../app/javascript/lib/locale_preference.js"

const supported = ["pt-BR", "en"]
const memory = (initial = {}) => {
  const data = { ...initial }
  return { getItem: key => data[key] ?? null, setItem: (key, value) => { data[key] = value }, data }
}
const throwing = { getItem() { throw new Error("blocked") }, setItem() { throw new Error("blocked") } }

test("reads a stored supported locale", () => {
  assert.equal(readPreference(memory({ [STORAGE_KEY]: "en" }), supported), "en")
})

test("ignores missing, unknown and tampered values", () => {
  assert.equal(readPreference(memory(), supported), null)
  assert.equal(readPreference(memory({ [STORAGE_KEY]: "xx" }), supported), null)
  assert.equal(readPreference(memory({ [STORAGE_KEY]: "<script>" }), supported), null)
})

test("treats unavailable storage as no preference", () => {
  assert.equal(readPreference(throwing, supported), null)
  assert.equal(savePreference(throwing, "en", supported), false)
})

test("saves only supported locales", () => {
  const storage = memory()
  assert.equal(savePreference(storage, "en", supported), true)
  assert.equal(storage.data[STORAGE_KEY], "en")
  assert.equal(savePreference(storage, "xx", supported), false)
  assert.equal(storage.data[STORAGE_KEY], "en")
})

test("redirects to the preferred language when the URL doesn't say otherwise", () => {
  const url = redirectUrl({ href: "https://x.test/deputados?q=ana", preferred: "en", current: "pt-BR", supported })
  assert.equal(url, "https://x.test/deputados?q=ana&locale=en")
})

test("stays put when already in the preferred language", () => {
  assert.equal(redirectUrl({ href: "https://x.test/", preferred: "en", current: "en", supported }), null)
})

test("stays put without a preference or with an unsupported one", () => {
  assert.equal(redirectUrl({ href: "https://x.test/", preferred: null, current: "pt-BR", supported }), null)
  assert.equal(redirectUrl({ href: "https://x.test/", preferred: "xx", current: "pt-BR", supported }), null)
})

test("an explicit ?locale= in the URL wins over the stored preference", () => {
  assert.equal(redirectUrl({ href: "https://x.test/?locale=pt-BR", preferred: "en", current: "pt-BR", supported }), null)
})
