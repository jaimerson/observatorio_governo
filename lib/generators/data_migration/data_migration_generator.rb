# rails g data_migration BackfillSlugs [--inline]
# Creates db/data/<timestamp>_backfill_slugs.rb. See docs/migrations.md for which kind to use.
class DataMigrationGenerator < Rails::Generators::NamedBase
  source_root File.expand_path("templates", __dir__)

  class_option :inline, type: :boolean, default: false,
                        desc: "Pure database work that runs between schema migrations (db:migrate:with_data)"

  def create_data_migration
    template "data_migration.rb.tt", File.join("db/data", "#{timestamp}_#{file_name}.rb")
  end

  private

  def timestamp
    @timestamp ||= Time.current.utc.strftime("%Y%m%d%H%M%S")
  end

  def inline? = options[:inline]
end
