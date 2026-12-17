# observatorio_governo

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
