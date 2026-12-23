# `rails db:migrate:with_data`: runs the pending schema migrations and the pending `inline!` data
# migrations in one pass, ordered by timestamp. That lets one deploy do "schema change, backfill,
# schema change that needs the backfill". Non-inline data migrations are left to `rake data:migrate`
# (after the rollout).
class SchemaAndDataMigrator
  def self.run = new.run

  def initialize(context: ActiveRecord::Base.connection_pool.migration_context, data: DataMigrator.new)
    @context = context
    @data = data
  end

  def run
    applied = @context.get_all_versions
    schema = @context.migrations.map(&:version).reject { |v| applied.include?(v) }
    inline = @data.pending_inline.index_by(&:version)

    DataMigrator.plan(schema, inline.keys).each do |version, kind|
      if kind == :schema
        @context.run(:up, version.to_i)
      else
        entry = inline.fetch(version)
        # Re-check: the list was taken before the schema migrations (and the table) ran.
        @data.run_one(entry, strict: true) unless @data.ran?(entry)
      end
    end
  end
end
