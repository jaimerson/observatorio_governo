# Bookkeeping for db/data (see DataMigrator). FetchCurrentMonthStats used to be an ordinary
# migration: carry its "already ran" mark over so production doesn't queue the pass again.
class CreateDataMigrations < ActiveRecord::Migration[8.1]
  def up
    create_table :data_migrations, id: false do |t|
      t.string :version, null: false, primary_key: true
      t.datetime :ran_at, null: false
    end

    execute <<~SQL.squish
      INSERT INTO data_migrations (version, ran_at)
      SELECT version, NOW() FROM schema_migrations WHERE version = '20261222100000'
    SQL
  end

  def down
    drop_table :data_migrations
  end
end
