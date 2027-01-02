# Observatório do Governo

**Live at <https://observatoriodogoverno.com.br>**

A way for people in Brazil to follow their elected representatives without
digging through government websites. The goal is to answer, in one convenient
place, questions like:

- What are they up to, and which **events** are they attending?
- What are they **voting** on, and how did they vote?
- What **propositions** have they authored?
- What are their **expenses**?
- How many days are they **actually working**?

Everything is built on the official, open (no credentials required) data of the
[Câmara dos Deputados](https://dadosabertos.camara.leg.br/swagger/api.html). The
Senate and other levels of government may follow.

## How data flows

```
 Câmara API ──▶ Camara::Client ──▶ Sidekiq jobs ──▶ PostgreSQL ──▶ Elasticsearch ──▶ our pages
   (Swagger        (throttled)       (async)         (local copy)    (search index)     (fast)
  source of truth)
```

- **The Swagger spec is the source of truth** (<https://dadosabertos.camara.leg.br/api/v2/api-docs>).
  New functionality starts from it, not from guesswork.
- **We never call their API while serving a request.** Pages read from our own
  database; background jobs keep it fresh. That keeps pages fast and keeps us up
  when their API is slow or down.
- **We are polite.** All API calls pass through a Redis-backed, fleet-wide
  rate limiter (`Camara::Throttle`, GCRA algorithm). Defaults: 10 requests/second,
  burst of 10 (`CAMARA_RATE_PER_SECOND`, `CAMARA_BURST`), which the API handled without a single error
  or 429 in our tests (details and gotchas in `docs/camara_api.md`). When the
  budget is spent the client raises `Camara::Throttled` rather than sleeping. The throttle
  puts the caller in line and says when its turn is: the job re-enqueues itself for exactly
  then and goes straight through, instead of retrying over and over. Sidekiq runs 10 threads
  (`SIDEKIQ_CONCURRENCY`) to keep up. Every API call is logged with its outcome.

## What's in it so far

- **Deputies** (`/deputados`): list + details, linked to their **party**, **state**
  (UF) and **legislature**, with a `kind` (federal / state; the Câmara API only
  serves federal deputies, so everything imported is federal). Parties have a
  **leader** (a deputy).
- **Home page:** a hero with a giant title, the search box (with autocomplete, ranked
  by relevance) and, behind them, an SVG cloud of deputies' photos, a different random
  sample on every refresh. The photos are animated in the browser: a gentle gravity pulls them
  toward the middle and they collide, then the motion fades until the cluster is almost still
  (`app/javascript/lib/cloud_simulation.js`; static for people who prefer reduced motion).
- **Deputies page** (`/deputados`): the search results and the full list, with state and
  party filters and pagination. Search finds deputies by name, party identifier or
  state, and mixes them (`maria PT`, `silva SP`); ignores accents; tolerates typos when
  nothing matches exactly. Backed by Elasticsearch (Searchkick); if Elasticsearch is
  down, the site falls back to a plain database search.
- **Declared assets** (`/deputados/:id/bens-declarados[/:ano]`): what each deputy declared to the electoral court when
  running, election by election back to 2006, charted on their page. Candidates of every election are stored too
  (TSE open data, imported weekly; see `docs/elections.md`).
- **Deputy page** with their data: years in office, spending, bills, and a card with how they voted
  (newest first, with a "load older votes" button). Anything not collected yet is marked "Em breve" or
  "Parcial" and shows no invented numbers. Votes are fetched by month (the API has no per-deputy endpoint):
  this and last month every three hours, the history a few months per run, newest first.
- The UI is in **Brazilian Portuguese** by default (`config/locales/pt-BR.yml`);
  `en.yml` mirrors it and `?locale=en` switches language (a flag dropdown in the header).
- **Privacy and cookies:** a privacy policy (`/politica-de-privacidade`, where the data
  comes from, LGPD rights) and a cookie policy (`/politica-de-cookies`), both
  translated, and a cookie banner (accept / decline). Nothing is stored in the browser
  before the visitor chooses; the only optional cookie is the language preference, set
  after "accept" (`CookieConsent`). If you add any cookie or browser storage, list it on
  the cookie policy page and put it behind consent unless it is strictly necessary.
- **Error pages** (404, 422, 500...) render in the site's layout (`ErrorsController`,
  `config.exceptions_app`); `public/500.html` is the static last resort.
- **`/sitemap.xml`** (an index of the files under `/sitemaps/`, generated from the database, cached 12 hours; each
  page is listed in both languages, deputy pages 20,000 to a file) and **`/robots.txt`** (dynamic, so it points to this site's own sitemap).

## Production settings

| Variable | Required | Meaning |
|---|---|---|
| `LGPD_CONTROLLER_NAME` | yes | Who runs the site (the LGPD "controlador"), named in the policies |
| `LGPD_CONTACT_EMAIL` | yes | Where people send requests about their data |
| `LGPD_DPO_NAME` | no | The data protection officer ("encarregado"), if there is one |
| `APP_HOST` | recommended | The public domain (comma-separated for several): enables Host header protection |
| `SENTRY_DSN` | recommended | Enables error monitoring (Sentry, server side only). Off when unset. No personal data is sent (see `config/initializers/sentry.rb`) |
| `SENTRY_RELEASE` | no | Release name (e.g. the git SHA) shown on Sentry issues |
| `SENTRY_TRACES_SAMPLE_RATE` | no | Share of requests traced (default `0.1` in production, `1.0` elsewhere) |
| `CSP_REPORT_ONLY` | no | Set to `1` to make the Content-Security-Policy report violations instead of blocking them |

The app refuses to boot in production without the two required `LGPD_*` variables
(image builds with `SECRET_KEY_BASE_DUMMY` are exempt), so a placeholder never goes live.

We store each deputy's CPF (as published by the API) for future use. It is never shown, indexed for search or logged.

## Fetching data

```sh
bundle exec rails fetch:all            # everything below, in order (several minutes)
bundle exec rails fetch:states         # UFs
bundle exec rails fetch:legislatures
bundle exec rails fetch:parties
bundle exec rails fetch:deputies       # needs states, legislatures and parties first
bundle exec rails fetch:party_details  # party leaders
bundle exec rails fetch:news           # the outlets' news feeds (docs/news.md); SOURCE=key for one
bundle exec rails fetch:deputy_details # FORCE=1 refetches everyone, not just stale ones
bundle exec rails fetch:stats          # this month's statistics, all deputies (also part of fetch:all)
bundle exec rails fetch:stats_history  # the next batch of older history for LIMIT=n deputies (default 5)
bundle exec rails searchkick:reindex CLASS=Deputy   # rebuild the search index
```

Rake tasks run inline, waiting out the throttle. In production the data refreshes
itself: a Sidekiq job scheduled daily at 03:00 (America/Sao_Paulo), via sidekiq-cron
in `config/initializers/sidekiq.rb`, starts a chain where each job enqueues the
next: states, legislatures, parties, deputies, then party leaders and the details of
deputies not refreshed in a week (spread out to match the throttle). Everything is
an idempotent upsert keyed by the API's own id (`external_id`), so it is safe to
re-run, and the search index is updated asynchronously as records change.

**Statistics** (years in office, spending, bills proposed and approved) come in two parts:

- **This month, for every deputy,** is part of the daily chain (and of `fetch:stats` / `fetch:all`).
  `StatsChain` goes deputy by deputy, one job in flight at a time, each job making one API
  call and then asking for the next step, which it works out from what is already stored: the
  deputy's office periods (`/deputados/{id}/historico`), their authored bills (`/proposicoes`),
  the status and full-text link of each bill presented this month (`/proposicoes/{id}`; the list
  can't be filtered by status) and this month's spending (`/deputados/{id}/despesas`). A data
  migration starts this pass once on deploy, so a new release has the month's figures soon.
- **The history before it** (older bills' statuses, spending back to 2009) is far too big to do in
  one go, so it is walked back a **batch** at a time (`STATS_BATCH_MONTHS` months, default 3):
  `ScheduleStatsBackfillJob` runs every 10 minutes and queues `FetchDeputyBackfillJob` for the
  deputies furthest behind (`STATS_BACKFILL_DEPUTIES` of them, default 50, a few seconds apart).
  Each one fetches the newest months of spending not stored yet and the status of the bills
  presented in them, then stops; the next run takes the next older batch. When nothing older is
  left the deputy is marked as done (`backfill_completed_at`) and is not queued again. Do a few
  by hand with `rake fetch:stats_history LIMIT=n`.

Every call to the API is logged (`camara_api path=... outcome=200 ms=...`; the outcome is the HTTP
status, `429` or `error`), which is how to see the real request rate and any trouble with its limits.

Every spending line is stored (type, supplier name and CNPJ/CPF, date, amount, link to the document) so the
numbers can be listed: click a figure on a deputy's page for the bills (with a link to each
one's full text on camara.leg.br) or the documents behind the spending. Supplier CNPJ/CPF
numbers are kept but never shown. Until a figure is complete the page marks it "Parcial" and says how much
is in. Spending is `valorDocumento - valorGlosa`: the API's `valorLiquido` has the sign flipped.
"Approved" means the bill became law or another norm ("Transformado em Norma Jurídica").

## Stack and setup

Rails 8.1 app (Ruby 4.0) with a server-rendered frontend: Hotwire (Turbo +
Stimulus), importmap, Propshaft and Tailwind CSS (standalone binary), so the app itself needs no Node.js (Node is only used to run the JavaScript unit tests).

**Stack:** PostgreSQL 17 · Redis · Elasticsearch 8 (Searchkick) · Sidekiq + sidekiq-cron (Active Job) · Tailwind CSS · RSpec · factory_bot · VCR + WebMock

## Development environment

The project is developed inside a devcontainer (`.devcontainer/`). PostgreSQL,
Redis and Elasticsearch run as plain processes **inside the same container**, with
no docker-compose. Elasticsearch is a single node with security off, listening on
localhost only (`ELASTICSEARCH_URL`, default `http://localhost:9200`), with a 512 MB
heap; it is installed in `/opt/elasticsearch` by the Dockerfile.

- `postCreateCommand` → `.devcontainer/setup.sh`: starts services, installs
  the Claude Code hook of [rtk](https://github.com/rtk-ai/rtk) (it shortens command output so
  agents use fewer tokens; only inside the container), runs `bundle install`, prepares the
  development and test databases.
- `postStartCommand` → `.devcontainer/start-services.sh`: starts PostgreSQL,
  Redis and Elasticsearch on every container start (idempotent; rerun it anytime;
  Elasticsearch takes up to a minute to come up).
- Only port **3000** (Rails) is forwarded to the host.
- Postgres uses peer auth over the local socket as the `vscode` superuser, with no password.
  Redis is at `redis://localhost:6379/0` (`REDIS_URL`).

The database data lives in the container, so rebuilding the container gives
you a fresh database (rerun `.devcontainer/setup.sh`).

### Signing in locally

Development doesn't use Google: run `bin/rails db:seed` (idempotent), open <http://localhost:3000/entrar> and pick one
of the three sample users. Signed in, the home page is the feed. More in [docs/accounts.md](docs/accounts.md).

### Running it with pandora

[pandora](https://github.com/jaimerson/pandora) runs Claude Code in a throwaway
container built from `.devcontainer/`, with its own clone of this repo, so you can
work on several branches at once without touching your local checkout.

1. **Install and set up pandora** (Linux/WSL2; macOS builds from source, see its README):

   ```sh
   curl -fsSL https://raw.githubusercontent.com/jaimerson/pandora/main/install.sh | bash
   pandora setup      # checks Docker, tmux, gh, the devcontainer CLI, your SSH agent and Claude token
   pandora doctor     # confirm everything is green
   ```

   Sessions clone over SSH, so load your key first: `eval "$(ssh-agent -s)" && ssh-add`.

2. **Get the project and start a session:**

   ```sh
   pandora clone jaimerson/observatorio_governo   # sparse clone: only .devcontainer/
   cd observatorio_governo
   pandora start my-task --branch my-task         # build or pull the image, clone inside, open Claude in tmux
   ```

   The first start builds the image (Elasticsearch included) and runs
   `.devcontainer/setup.sh`, which starts PostgreSQL, Redis and Elasticsearch and prepares
   the databases. Later sessions reuse the cached image. The session clones `origin`, so
   push any branch you want it to see.

3. **Run the app** inside the session (Claude can do this for you, or use `pandora shell my-task`):

   ```sh
   bin/dev                                  # Rails on 3000 + Sidekiq + Tailwind watcher
   bundle exec rails fetch:all              # first time only: loads parties, states and deputies
   ```

   Port 3000 is forwarded automatically to `http://localhost:3000` (or the next free port,
   which pandora prints). To pick a port yourself: `pandora port add my-task 3000`.
   Elasticsearch takes up to a minute to come up after the container starts.

4. **Pause, resume, clean up:**

   ```sh
   pandora stop my-task            # Claude saves its context, the container stops
   pandora resume my-task          # same container and database, Claude continues
   pandora stop my-task --prune    # done: removes the container, volume and port forwards
   ```

Everything runs inside the container, so its database is separate from any other session
and disappears with `--prune`. Commit and push from inside the session to get changes out;
nothing is written to your local checkout.

To have Claude split several issues among pandora sessions and supervise them, ask it to act as a supervisor from
inside tmux: the `supervising-pandora-sessions` skill (`.claude/skills/`) describes how.

## Everyday commands

```sh
bin/dev                 # Rails server (port 3000) + Sidekiq worker, via Procfile.dev
bundle exec rspec       # run the test suite (includes the JavaScript tests, which need Node)
node --test spec/javascript/*.test.mjs   # just the JavaScript tests
bin/rubocop             # lint (rubocop-rails-omakase)
bin/brakeman            # security scan
bin/ci                  # setup + lint + tests + security audits (config/ci.rb)
bin/rails db:migrate    # run migrations
```

The Sidekiq dashboard is mounted at <http://localhost:3000/sidekiq> in development.

## Testing conventions

- Specs live in `spec/`; files in `spec/support/` are auto-loaded.
- Factories go in `spec/factories/` (FactoryBot methods are included globally;
  generators create factories instead of fixtures).
- External HTTP is blocked by WebMock. Tag an example with `:vcr` to record and
  replay its HTTP calls; cassettes are saved in `spec/fixtures/vcr_cassettes/`.
- Jobs use the `:test` Active Job adapter in specs, so nothing is pushed to Redis.

## License

Anyone may use, copy, host, modify and distribute this project, including commercially, under the
[Observatório do Governo license](LICENSE), as long as they:

1. **Give visible credit**, on the site or service too: "Based on an
   [original project](https://github.com/jaimerson/observatorio_governo) by Jaimerson Araújo".
2. **Don't knowingly misrepresent the data** for political, personal or financial gain. Accurate use,
   including criticism, journalism and campaigning, is fine.
3. **Keep the same conditions** on copies and modified versions they distribute.

This is a summary; the [LICENSE](LICENSE) file is what applies. Because of the second condition the project is
source-available rather than "open source" as the Open Source Initiative defines it. The public data
itself belongs to its sources and is not covered.

By contributing, you agree that your contribution is under the same license: see [CONTRIBUTING.md](CONTRIBUTING.md).
