# Run by the deploy after the rollout, once Elasticsearch is back up (k8s/templates/post-deploy-job.yml).
# Neither step may fail the deploy: problems are reported and the next deploy tries again.
namespace :search do
  desc "Rebuild the search index (new index, then swap the alias)"
  task rebuild: :environment do
    SearchIndexer.rebuild
  end
end

namespace :data do
  desc "Run pending data migrations from db/data"
  task migrate: :environment do
    DataMigrator.run
  end
end

namespace :deploy do
  desc "After a rollout: run the data migrations, then rebuild the search index"
  task after: %w[data:migrate search:rebuild]
end

namespace :db do
  namespace :migrate do
    desc "Run pending schema migrations and inline data migrations (db/data) together, ordered by timestamp"
    task with_data: %i[load_config environment] do
      # A brand-new database is created and loaded from schema.rb, as db:prepare does.
      fresh = begin
        !ActiveRecord::Base.connection.table_exists?("schema_migrations")
      rescue ActiveRecord::NoDatabaseError
        true
      end
      Rake::Task["db:prepare"].invoke if fresh

      SchemaAndDataMigrator.run
      Rake::Task["db:_dump"].invoke
    end
  end
end
