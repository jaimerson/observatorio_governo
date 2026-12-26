# The home feed: one row per event (a vote, an expense, a bill, a news article), built from our own tables by
# RefreshFeedJob. It carries the deputies involved, their parties on the date of the event and their states, so that
# "following" matches without showing an item twice.
class CreateFeedItems < ActiveRecord::Migration[8.1]
  def change
    create_table :feed_items do |t|
      t.string :kind, null: false
      t.bigint :subject_id, null: false # votes, expenses, propositions or news_articles, by kind
      t.datetime :occurred_at, null: false
      t.bigint :deputy_ids, array: true, null: false, default: []
      t.bigint :party_ids, array: true, null: false, default: []
      t.bigint :state_ids, array: true, null: false, default: []
    end

    add_index :feed_items, %i[kind subject_id], unique: true
    add_index :feed_items, %i[occurred_at id]
    add_index :feed_items, :deputy_ids, using: :gin
    add_index :feed_items, :party_ids, using: :gin
    add_index :feed_items, :state_ids, using: :gin
  end
end
