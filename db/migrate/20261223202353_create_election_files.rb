# The TSE's election files we import (one "candidacies" and one "assets" ZIP per election year) and where we are
# with each: see FetchElectionFilesJob and ImportElectionFileJob.
class CreateElectionFiles < ActiveRecord::Migration[8.1]
  def change
    create_table :election_files do |t|
      t.integer :election_year, limit: 2, null: false
      t.integer :kind, limit: 2, null: false # 0 candidacies, 1 assets
      t.string :url, null: false
      t.datetime :remote_modified_at # Last-Modified of the version we imported
      t.datetime :started_at # claimed by a running import
      t.datetime :imported_at
      t.datetime :failed_at
      t.integer :rows_count
      t.boolean :pending, null: false, default: false
      t.timestamps
    end

    add_index :election_files, %i[election_year kind], unique: true
  end
end
