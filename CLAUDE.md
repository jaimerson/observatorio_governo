# CLAUDE.md

Observatório do Governo: helps Brazilians follow their elected representatives
(expenses, votes, events, authored propositions, days worked). See README.md for
the purpose and the development environment.

## Ground rules

1. **The Swagger/OpenAPI spec is the source of truth** for the Câmara dos
   Deputados API when adding any functionality: <https://dadosabertos.camara.leg.br/swagger/api.html>
   (machine-readable spec: <https://dadosabertos.camara.leg.br/api/v2/api-docs>).
   Check endpoint parameters, response schemas and pagination there, and verify
   against a real response, before writing a client method or a model.
2. **Always fetch their data asynchronously.** Never call the Câmara API inside a
   web request, view, or controller; those read only from our database. Fetching
   happens in Sidekiq jobs (Active Job), for speed and fault tolerance.
3. **Always go through `Camara::Client`**, which takes a slot from the shared
   `Camara::Throttle` before each call. Don't use Net::HTTP/other clients directly
   against their API. The client raises `Camara::Throttled` instead of sleeping,
   so only call it from jobs that `include CamaraApi` (handles throttling
   reschedule with jitter, and retries `Camara::Error` with backoff). The one
   exception is rake tasks, which are not requests: they wrap calls in `Camara::Patiently`.
4. Jobs must be **idempotent** (upsert by the API's id, `upsert_all ... unique_by`),
   and one job should make **one API call**; enqueue a follow-up job for the next
   page (see `FetchPartiesJob`).
5. Data we mirror is never deleted just because it vanished from the API unless a
   task is explicitly written for that.

## Git workflow

- **Never commit to or push to `main`.** All work happens on a feature branch and
  reaches `main` only through a pull request.
- Branch names use only lowercase letters, digits and dashes (`[a-z0-9-]`), e.g.
  `add-parties-fetcher`. No slashes, underscores, uppercase or dots.
- **Before pushing and opening a pull request, do an overall review of the diff**,
  with particular attention to security: secrets or personal data in code, logs or
  fixtures; injection (SQL, command, header); unsafe parsing of API responses;
  mass assignment; and anything that makes outbound calls outside `Camara::Client`.
  Run `bin/ci` (lint, tests, brakeman, bundler-audit) and fix what it finds.
- Commit or push only when asked.

## Conventions

- Code, tables and columns are in **English**; map from the API's Portuguese keys
  in one place (e.g. `Party.attributes_from_api`). Name the column holding an id that comes from the API `external_id` (never `camara_id` or similar), and don't assume API fields mean what their names suggest (a party's `sigla` is stored as `identifier`; `AVANTE` is not an acronym).
- Each endpoint gets: a `Camara::Client` method, a model, a `Fetch…Job`, and a
  rake task under `fetch:` (`lib/tasks/fetch.rake`) that runs the fetch **synchronously**
  (rake is not a web request) by wrapping client calls in `Camara::Patiently`, which
  sleeps through throttling. Add recurring fetches to the cron list in
  `config/initializers/sidekiq.rb` (sidekiq-cron).
- Layout: `app/lib/clients/camara/` (API client + throttle; a nested autoload root, so the namespace is `Camara::`, not `Clients::Camara::`), `app/jobs/` (+ `concerns/camara_api.rb`).

## Commands

```sh
bin/dev                  # Rails (3000) + Sidekiq
bundle exec rspec        # tests (HTTP blocked by WebMock; Redis and Postgres are real)
bin/rubocop              # lint (omakase)
bin/ci                   # everything CI runs
bundle exec rails fetch:parties
```

## Testing

- Never hit the real API in specs: stub with WebMock or record a VCR cassette (`:vcr`).
- Inject a double for `Camara::Throttle` when testing the client; the throttle's own
  spec uses the real local Redis with a throwaway key.
