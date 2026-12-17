# Observatório do Governo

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
 Câmara API ──▶ Camara::Client ──▶ Sidekiq jobs ──▶ PostgreSQL ──▶ our pages
   (Swagger        (throttled)       (async)         (local copy)     (fast)
  source of truth)
```

- **The Swagger spec is the source of truth** (<https://dadosabertos.camara.leg.br/api/v2/api-docs>).
  New functionality starts from it, not from guesswork.
- **We never call their API while serving a request.** Pages read from our own
  database; background jobs keep it fresh. That keeps pages fast and keeps us up
  when their API is slow or down.
- **We are polite.** All API calls pass through a Redis-backed, fleet-wide
  rate limiter (`Camara::Throttle`, GCRA algorithm). Defaults: 2 requests/second,
  burst of 2 (`CAMARA_RATE_PER_SECOND`, `CAMARA_BURST`). When the budget is spent
  the client raises `Camara::Throttled` rather than sleeping, and the job
  re-enqueues itself for when a slot is free.

## Fetching data

```sh
bundle exec rails fetch:parties    # fetches and stores all parties right now (synchronous)
```

Rake tasks run inline, waiting out the throttle. The same fetch also runs daily at
03:00 (America/Sao_Paulo) as a Sidekiq job, scheduled with sidekiq-cron in
`config/initializers/sidekiq.rb`. Both are idempotent upserts keyed by the API's own
id (`external_id`), so they are safe to re-run.

## Stack and setup

Rails 8.1 app (Ruby 4.0) with a minimal, server-rendered frontend built on
Rails defaults: Hotwire (Turbo + Stimulus), importmap and Propshaft, so no Node.js.

**Stack:** PostgreSQL 17 · Redis · Sidekiq (Active Job) · RSpec · factory_bot · VCR + WebMock

## Development environment

The project is developed inside a devcontainer (`.devcontainer/`). PostgreSQL and
Redis run as plain processes **inside the same container**, with no docker-compose.

- `postCreateCommand` → `.devcontainer/setup.sh`: starts services, runs
  `bundle install`, prepares the development and test databases.
- `postStartCommand` → `.devcontainer/start-services.sh`: starts PostgreSQL and
  Redis on every container start (idempotent; rerun it anytime).
- Only port **3000** (Rails) is forwarded to the host.
- Postgres uses peer auth over the local socket as the `vscode` superuser, with no password.
  Redis is at `redis://localhost:6379/0` (`REDIS_URL`).

The database data lives in the container, so rebuilding the container gives
you a fresh database (rerun `.devcontainer/setup.sh`).

## Everyday commands

```sh
bin/dev                 # Rails server (port 3000) + Sidekiq worker, via Procfile.dev
bundle exec rspec       # run the test suite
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
