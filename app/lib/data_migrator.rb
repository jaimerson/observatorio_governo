# Runs the data migrations in db/data, oldest first, recording each in `data_migrations`.
#
# `run` (after the rollout) does every pending one and never raises: it stops at the first failure
# (later ones may depend on it), reports it and leaves it pending, so the next deploy tries again.
# `run_one(..., strict: true)` is for the inline ones in `db:migrate:with_data`, where a failure must
# stop the deploy like a failed schema migration.
class DataMigrator
  DIR = Rails.root.join("db/data")
  FILE = /\A(?<version>\d{14})_(?<name>[a-z0-9_]+)\.rb\z/

  Record = Class.new(ActiveRecord::Base) { self.table_name = "data_migrations" }

  Entry = Struct.new(:version, :path) do
    def name = path.basename.to_s[FILE, :name]

    def migration_class
      load path
      name.camelize.constantize
    end
  end

  def self.run(dir: DIR) = new(dir).run

  # The order schema and inline data migrations run in: [[version, :schema | :data], ...], oldest first
  # (a schema migration goes first on a tie).
  def self.plan(schema_versions, data_versions)
    (schema_versions.map { |v| [ v.to_s, :schema ] } + data_versions.map { |v| [ v.to_s, :data ] })
      .sort_by { |version, kind| [ version, kind == :schema ? 0 : 1 ] }
  end

  def initialize(dir = DIR)
    @dir = Pathname(dir)
  end

  def pending
    ran = ran_versions
    entries.reject { |entry| ran.include?(entry.version) }
  end

  def ran?(entry) = ran_versions.include?(entry.version)

  def pending_inline
    pending.select { |entry| entry.migration_class.inline }
  end

  def run
    pending.each { |entry| return false unless run_one(entry) }
    true
  end

  def run_one(entry, strict: false)
    Rails.logger.info("Data migration #{entry.version} #{entry.name}")
    entry.migration_class.new.up
    Record.create!(version: entry.version, ran_at: Time.current)
    true
  rescue StandardError => e
    raise if strict

    IssueReporter.warn("Data migration #{entry.version} #{entry.name} failed (#{e.class}: #{e.message}); " \
                       "it stays pending", fingerprint: "data-migration-failed")
    false
  end

  private

  # The table is created by a schema migration, which `db:migrate:with_data` has not run yet when it
  # first lists what is pending (nothing can have run before the table exists).
  def ran_versions
    Record.connection.table_exists?(Record.table_name) ? Record.pluck(:version) : []
  end

  def entries
    @dir.glob("*.rb").filter_map do |path|
      version = path.basename.to_s[FILE, :version]
      Entry.new(version, path) if version
    end.sort_by(&:version)
  end
end
