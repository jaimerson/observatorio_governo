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
3. **Always go through `Camara::Client`** (throttling and API gotchas: `docs/camara_api.md`), which takes a slot from the shared
   `Camara::Throttle` before each call. Don't use Net::HTTP/other clients directly
   against their API. The client raises `Camara::Throttled` instead of sleeping,
   so only call it from jobs that `include CamaraApi` (handles throttling
   reschedule with jitter, and retries `Camara::Error` with backoff). The client also
   consults the shared `Camara::CircuitBreaker`: after a 429, 5xx or network failure it raises
   `Camara::CircuitOpen` (handled like `Throttled`) while it backs off exponentially, lets one
   probe through, and alerts Sentry only once failures persist (`CAMARA_ALERT_AFTER`, default 5). The one
   exception is rake tasks, which are not requests: they wrap calls in `Camara::Patiently`.
   **News feeds** (`docs/news.md`) are fetched only through `News::Client` (per-host throttle and breaker), from
   jobs and rake tasks; only headline, outlet, date, link, an excerpt of about 300 characters of the feed's summary and, for outlets with
   `image_hosts`, the article's picture with its credit are ever shown. An article's full
   text, when the feed carries it, is stored in `news_articles.full_text` and never rendered, indexed or logged.
   **The TSE's election data** (candidates and declared assets, `docs/elections.md`) comes only through `Tse::Client`,
   from jobs and rake tasks like the Câmara's. It is bulk ZIPs, not an API, so there is no throttle: files are imported
   one at a time (`ImportElectionFileJob`). Candidates' CPFs are kept only to tie them to deputies.
4. Jobs must be **idempotent** (upsert by the API's id, `upsert_all ... unique_by`),
   and one job should make **one API call**; enqueue a follow-up job for the next
   page (see `PaginatedFetch`). The daily refresh is a chain (states, legislatures,
   parties, deputies, details), each job enqueueing the next; add new resources to
   the chain in dependency order rather than adding unordered cron entries. Statistics for the current month are such a chain
   (`StatsChain`: deputy by deputy, each step derived from the database). The history is too big
   for that pass: `ScheduleStatsBackfillJob` (every 10 minutes) queues `FetchDeputyBackfillJob`, which
   fetches one deputy's next older batch (`STATS_BATCH_MONTHS` months) and stops, until nothing older
   is left and the deputy is marked done (`backfill_completed_at`). Votes are different: the API has no
   per-deputy endpoint, so history is walked by month, shared by all deputies (`ScheduleVotingsBackfillJob` every
   30 minutes, `VotingPlan`; `FetchRecentVotingsJob` keeps this and last month fresh). A bill is one `propositions`
   row however many votings or authors point at it. A data migration kicks off the current-month pass on deploy
   (queued, never run inside the migration).
   **Schema migrations (`db/migrate`) never queue jobs, call the API or touch Elasticsearch** (a spec guards this):
   they run before the new code is rolled out, so a job could reach a Sidekiq pod that doesn't know it. Such work
   goes in a **data migration** (`db/data/<timestamp>_<name>.rb`, a `DataMigration` subclass, idempotent), which the
   deploy runs after the rollout with Elasticsearch up (`rails data:migrate`). **Data migrations never reindex**
   (`Deputy.reindex`, `reindex_records`): the search index is rebuilt at the end of every deploy, after them
   (`search:rebuild`). Data work that must sit between two schema migrations is an `inline!` data migration (pure
   database work) run by `rails db:migrate:with_data`, which interleaves both kinds by timestamp. Use a regular data
   migration for anything that needs the new code or a worker (above all **scheduling jobs**, e.g. queueing a fetch
   for existing rows after adding a statistic: queue it, don't do the long work inline); use `inline!` only for
   a backfill that must sit between two schema migrations (expand/contract). Create either with
   `rails g data_migration Name [--inline]`. See `docs/migrations.md`.
   **Create every migration with the generators (`bin/rails g migration ...`, `bin/rails g data_migration ...`) and
   never write the file or its timestamp by hand**: an invented timestamp can sort before migrations that already ran.
5. Data we mirror is never deleted just because it vanished from the API unless a
   task is explicitly written for that.
6. **Everything the user reads goes through I18n.** The UI is in pt-BR by default;
   put every string in `config/locales/pt-BR.yml` and mirror it in `en.yml` (a spec
   checks the keys match; missing translations raise in dev and test). Never hard-code
   user-facing text in views, helpers or controllers. Text that comes from the API
   (names, a deputy's "situação") is data and is shown as received.
7. **Don't store personal data we don't need.** The one deliberate exception is the
   deputies' CPF, which the API publishes and we keep (`deputies.cpf`, 11 digits) for
   future use: never render it, index it (`search_data`), log it (it is in
   `filter_parameters`) or put it in URLs. Spending lines keep the supplier's name and CNPJ/CPF
   (`expenses.supplier_tax_id`, digits only; published with each document): like the deputies' CPF, never render, index or log it,
   since it can be a private person's. Third-party URLs are stored only if http(s) (`HttpUrl.sanitize`) and
   rendered through `external_link`. Whatever personal or sensitive data we do store must also be scrubbed in
   `script/obfuscate.sql`, which builds the development database dump (`docs/backups.md`): add it in the same PR
   (the TSE candidates who are not deputies are deleted there).
8. **Nothing is stored in the browser before the visitor consents**, except what is
   strictly necessary. Cookies and `localStorage` count alike: the only cookies are
   `cookie_consent` and, after accepting, `locale` and Google Analytics' `_ga`/`_ga_<id>` (see `CookieConsent` and
   `docs/analytics.md`). Any new cookie or
   browser storage must be listed on the cookie policy page (`legal.cookies.list`) and gated
   by consent unless strictly necessary. Accounts (`docs/accounts.md`) add a `login`
   cookie, set on signing in. For anonymous visitors, the session is used only on the sign-in and account pages: what
   they see of a public page must not read or write it (it sets a cookie). Forms for signed-in people may (the
   header's sign-out), and no page adds `csrf_meta_tags`. The Content-Security-Policy
   (`config/initializers/content_security_policy.rb`) blocks inline scripts and styles and any
   third-party host: no `style=` attributes or inline `<script>` in views (use Tailwind classes and
   Stimulus), and a new external host (images, fonts, APIs) must be added to the policy and the privacy policy.
   Users' names and e-mail addresses are never logged, sent to Sentry or put in job arguments or URLs.
   Error monitoring (Sentry) is server side only and must not receive personal data (`ErrorReporting.scrub`).
   Public search/suggestion endpoints are rate limited (`rate_limit` in `DeputiesController`).
9. **Search runs on Elasticsearch (Searchkick), queried only through
   `DeputySearch`**, which falls back to Postgres if Elasticsearch is unreachable.
   `upsert_all` skips callbacks, so imports must call the model's `reindex_records`
   (see `DeputyImporter.page`). Indexing is async (`callbacks: :async`).

## Reporting problems

Use `IssueReporter.warn` / `.error` (`app/lib/issue_reporter.rb`) instead of a bare `Rails.logger.warn/error` for
anything worth somebody's attention: it logs and reports to Sentry with the same severity. Pass a `fingerprint:` to
group messages that differ only in numbers or ids, and never put personal data in the message or `extra`. Plain
`Rails.logger` stays for debug/info noise.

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
  in one place (e.g. `PartyImporter.attributes_from_api`). Name the column holding an id that comes from the API `external_id` (never `camara_id` or similar), and don't assume API fields mean what their names suggest (a party's `sigla` is stored as `identifier`; `AVANTE` is not an acronym). This holds for every source, not only the Câmara's: a party's abbreviation (the TSE's `SG_PARTIDO`) is `party_identifier` in our columns, never `acronym`.
- Each endpoint gets: a `Camara::Client` method, a model, a `Fetch…Job`, and a
  rake task under `fetch:` (`lib/tasks/fetch.rake`) that runs the fetch **synchronously**
  (rake is not a web request) by wrapping client calls in `Camara::Patiently`, which
  sleeps through throttling. Add recurring fetches to the cron list in
  `config/initializers/sidekiq.rb` (sidekiq-cron).
- The `deputies` table also holds people who are not in office. Search, lists and the sitemap cover everyone, and
  wherever a name is listed it carries `deputies/status_tag`. The list is alphabetical ignoring case and accents; a
  search ranks by relevance, then in office, then name (`DeputySearch`). What shows who holds seats now (photo cloud,
  benches) starts from `Deputy.in_office`. **Recurring refreshes are for `Deputy.active` only** (in office or on
  temporary leave); someone who stops being active gets one final refresh (`Deputy#final_refresh_due?`,
  `StatsChain.final_step`). The others (thousands: every legislature) are collected once, a batch per run
  (`ScheduleCatchUpJob`, `ScheduleStatsBackfillJob`). See `spec/requests/former_deputies_spec.rb`.
- UI: server-rendered ERB with Tailwind CSS (utility classes in views, no custom CSS
  unless unavoidable); small Stimulus controllers for interactivity; keep it accessible
  (labels, ARIA for the autocomplete combobox, keyboard support).
- Browser logic worth testing goes in a pure module under `app/javascript/lib/` (no DOM
  access; see `cloud_simulation.js`) with a Stimulus controller on top; test it with
  Node's built-in runner (`node --test spec/javascript/*.test.mjs`, no npm packages), which RSpec also runs.
  Anything animated must respect `prefers-reduced-motion` and pause when off-screen.
- Statistics we can't compute yet are shown as clearly-marked placeholders ("Em
  breve") with no numbers: never display fake data about real people.
- Policies, the banner and error pages are translated like everything else
  (`config/locales/site.*.yml`). Who runs the site comes from `LGPD_*` env vars, never hard-coded.
- **Goal: every env var and secret is managed through GitHub** (Environments' Variables and Secrets), applied by the
  deploy workflow, none created by hand on the cluster. Moving to a new host (e.g. a managed Kubernetes provider)
  should need no manual intervention beyond running the setup script and pointing the GitHub deployment at the new
  host. `docs/deploy.md` is the source of truth for what is a Variable, a Secret, or (for now, being phased out)
  still manual; check it before assuming a given credential's category.
- Controllers stay thin: build one **view model** (`app/view_models/`, e.g. `DeputyExpensesViewModel.new(deputy,
  params.slice(:ano, :mes, :pagina))`) from the whitelisted params and assign it to `@view_model`; the view reads
  everything from it (queries, pagination, derived figures) instead of a pile of instance variables and logic in the
  controller or view. Lines stay within 120 columns (RuboCop enforces it).
- **The deputy page loads through one SQL query**, `DeputyPageQuery` (`app/queries/deputy_page_query.rb`), not through
  view models that each ask the database: a new section of that page adds a CTE and a column to it (and a case to
  its spec), never a query in a view, decorator or partial. The statistics' rules (what counts as time in office, as
  approved...) live in that SQL, tied to `ExpensePlan`'s by a spec. Measure with `script/load_test.rb`
  (`docs/performance.md`) before and after a change to the page. The CPF stays out of the query's columns.
- Models hold persistence (associations, validations, scopes) and the search index only. Parsing and importing API responses lives in `app/importers/` (`DeputyImporter.page`, `.detail`...), view-shaped data in plain objects built from permitted params (`DeputiesIndex`). `Camara::SyncFetch` methods are `fetch_*`.
- Static assets (flags, images) go in `app/assets/images/`, not inline in helpers or views. The layout of the home photo cloud is a frontend concern (`lib/cloud_layout.js`); the server only supplies photo URLs.
- Layout: `app/lib/clients/camara/` (API client + throttle; a nested autoload root, so the namespace is `Camara::`, not `Clients::Camara::`), `app/jobs/` (+ `concerns/camara_api.rb`, `concerns/paginated_fetch.rb`), `app/models/deputy_search.rb`.

## Commands

```sh
bin/dev                  # Rails (3000) + Sidekiq + Tailwind watcher
bundle exec rspec        # tests (HTTP blocked by WebMock; Postgres, Redis and Elasticsearch are real)
bin/rubocop              # lint (omakase)
bin/ci                   # everything CI runs
script/load_test.rb      # load test a production-mode server on this machine (docs/performance.md)
bundle exec rails fetch:all   # or fetch:states, :legislatures, :parties, :deputies, ...
```

In the devcontainer a Claude Code hook runs many commands through [rtk](https://github.com/rtk-ai/rtk),
which shortens their output: `bundle exec rspec` becomes `rtk rspec`, and so on. A summary can leave out what you need
(for a failed example, the "expected / got" lines): run the `rtk recall ID` it prints to see the full output, or
`rtk bypass COMMAND` for the raw output of a command.

## Testing

- Examples tagged `:search` run against the real local Elasticsearch (index prefix
  `observatorio_test`, deleted after each example); all others never touch it, and
  pages that search take the Postgres fallback there. Use `refresh_search_index`
  after creating records.
- Behaviour that only exists in the browser (Stimulus controllers: autocomplete, focus, real clicks) gets a
  browser spec in `spec/system/` (`type: :system`): headless Chromium through Cuprite (`spec/support/browser.rb`;
  Chromium is in the devcontainer; `BROWSER_PATH` overrides where it is). They need the built CSS
  (`bin/rails tailwindcss:build`) and are slow, so keep them to what a request spec cannot check. Write the
  failing browser spec first when a UI bug is reported, e.g. hold the mouse down (`page.driver.browser.mouse`)
  rather than only `click`, since real clicks are not instantaneous.
- Never hit the real API in specs: stub with WebMock or record a VCR cassette (`:vcr`).
- Sanity-check specs, above all for data migrations, are fine while developing but must be removed before merging.
  Don't even commit them, unless handing the work over or cutting it off midway to resume later; then flag each one
  with a comment at the top saying it is to be removed before merging.
- Inject a double for `Camara::Throttle` when testing the client; the throttle's own
  spec uses the real local Redis with a throwaway key.
