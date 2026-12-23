# Migrations: schema and data

Two kinds, kept apart because a deploy runs them at different moments.

| | Schema migration | Data migration |
|---|---|---|
| Where | `db/migrate/` | `db/data/` |
| What | Changes the **structure**: tables, columns, indexes, constraints. | Changes or creates **data**: backfills, moving values, queueing jobs that fetch or recompute. |
| Base class | `ActiveRecord::Migration` | `DataMigration` (define `up`, make it idempotent) |
| Recorded in | `schema_migrations` | `data_migrations` |
| Runs | Before the rollout, in the deploy's migration Job. | After the rollout (new code in web **and** Sidekiq, Elasticsearch up), in the post-deploy Job. |

Rollbacks revert code, not the schema, so a schema migration must stay compatible with the
previous release (add a column first, remove it in a later deploy).

## Rules

- **Schema migrations never queue jobs, call the API or touch Elasticsearch.** They run before the new
  code is live, so a job could reach a Sidekiq pod that doesn't know it yet. A spec checks `db/migrate`.
- **Data migrations never reindex** (no `Deputy.reindex`, no `reindex_records`). The search index is
  rebuilt at the end of every deploy, after the data migrations, so it picks up whatever they changed.
  The same rebuild covers a change to the Searchkick options or `search_data`: no migration needed.
- A data migration that fails is reported to Sentry and stays pending (later ones wait); the deploy
  itself is not failed or rolled back, and the next deploy tries again.
- File names are `<timestamp>_<snake_case_name>.rb` (14 digits, like schema migrations, and not in the
  future) defining the camelized class: `<timestamp>_backfill_x.rb` → `BackfillX`.
- **Always create them with the generators** (`bin/rails g migration`, `bin/rails g data_migration`), never by
  hand: the generator stamps the real current time, so the order against other migrations is the real order.
  Typing a round or invented timestamp can sort a file before something it depends on, or before one that
  already ran in production.

## Creating one

```sh
bin/rails g data_migration BackfillSlugs            # runs after the rollout
bin/rails g data_migration BackfillSlugs --inline   # runs between schema migrations
```

This writes `db/data/<timestamp>_backfill_slugs.rb` with the class and an empty `up`.

## Which kind?

**Regular data migration (the default)**: anything that needs the new code running everywhere, or a
worker, or the outside world. Typical uses:
- **Scheduling jobs**: kick off a fetch or recompute for existing rows, for example
  `FetchCurrentStatsJob.perform_later` after adding a statistic. It runs after the rollout, so the job
  reaches a Sidekiq pod that knows it. Keep it to *queueing*: a deploy gives the post-deploy Job ten
  minutes, so long work belongs in the jobs it queues.
- One-off corrections that use the app's models or services.

**`inline!` data migration**: only when the data work has to sit **between two schema migrations** and
is pure database work (no jobs, no API, no Elasticsearch, nothing slow: it holds up the rollout). The
usual case is expand/contract: add a nullable column, backfill it, then make it `NOT NULL` or drop the
old one. If nothing has to run between schema steps, use a regular one.

Either way it must be idempotent, and never reindexes.

## Data work between two schema migrations: `inline!`

Sometimes a schema change needs its data first (add a nullable column, fill it, then make it `NOT NULL`).
Mark that data migration `inline!`:

```ruby
class BackfillSlugs < DataMigration
  inline!

  def up
    Deputy.where(slug: nil).find_each { |d| d.update_columns(slug: d.name.parameterize) }
  end
end
```

`rails db:migrate:with_data` runs the pending schema migrations and the pending `inline!` data
migrations **together, ordered by timestamp**, so the three steps ship in one deploy. The deploy's
migration Job runs it instead of `db:migrate`. An inline migration runs before the rollout, so it must be
**pure database work** (no jobs, no API, no Elasticsearch), and if it fails the deploy stops, like a
failed schema migration. Anything else stays a normal data migration and runs afterwards via
`rails data:migrate`.

A brand-new database is created and loaded from `schema.rb` first (as `db:prepare` does).
