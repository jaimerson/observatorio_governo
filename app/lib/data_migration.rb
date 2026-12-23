# Base class for the files in db/data (named like migrations: <timestamp>_<snake_case_name>.rb, defining
# the camelized class, with an idempotent `up`). See docs/migrations.md for what goes where.
#
# Two kinds:
# - default: runs AFTER the rollout (`rake data:migrate`, new code live everywhere), so it may queue
#   jobs. Use this for anything that needs a worker or the API.
# - `inline!`: pure database work (backfill a column, move data) that must happen between two schema
#   migrations. `rails db:migrate:with_data` runs it interleaved with them by timestamp, before the
#   rollout, so it must not queue jobs, call APIs or touch Elasticsearch.
#
# Neither kind reindexes: the search index is rebuilt at the end of every deploy.
class DataMigration
  class_attribute :inline, instance_accessor: false, default: false

  def self.inline! = self.inline = true

  def up
    raise NotImplementedError
  end

  def say(message)
    Rails.logger.info("[data migration #{self.class.name}] #{message}")
  end
end
