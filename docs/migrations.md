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
  future) defining the camelized class: `20261223100000_backfill_x.rb` → `BackfillX`.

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
