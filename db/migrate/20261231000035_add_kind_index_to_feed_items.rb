# The feed reads each kind on its own, newest first.
class AddKindIndexToFeedItems < ActiveRecord::Migration[8.1]
  def change
    add_index :feed_items, %i[kind occurred_at id]
  end
end
