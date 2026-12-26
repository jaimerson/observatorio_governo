import { test } from "node:test"
import assert from "node:assert/strict"
import { analyticsCookieNames, cookieDomains, pageLocation, pageReferrer } from "../../app/javascript/lib/analytics.js"

test("the page address loses its query string and fragment", () => {
  assert.equal(pageLocation("https://site.example/deputados?q=maria&uf=SP#x"), "https://site.example/deputados")
})

test("the referrer keeps our paths, and only the origin of other sites", () => {
  const origin = "https://site.example"
  assert.equal(pageReferrer(`${origin}/deputados?q=maria`, origin), `${origin}/deputados`)
  assert.equal(pageReferrer("https://search.example/search?q=maria", origin), "https://search.example/")
  assert.equal(pageReferrer("", origin), "")
})

test("Analytics cookies are recognised, and no others", () => {
  assert.deepEqual(analyticsCookieNames("locale=en; _ga=1; _ga_ABC123=2; _gallery=3"), ["_ga", "_ga_ABC123"])
})

test("cookies are expired on the host and on its parent domains", () => {
  assert.deepEqual(cookieDomains("www.site.com.br"),
    ["", "www.site.com.br", ".www.site.com.br", ".site.com.br", ".com.br"])
  assert.deepEqual(cookieDomains("localhost"), ["", "localhost"])
})
