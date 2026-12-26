# Articles read from the outlets' feeds: headline, link, date and the feed's short description, nothing else.
class CreateNewsArticles < ActiveRecord::Migration[8.1]
  def change
    create_table :news_articles do |t|
      t.string :source_key, null: false
      t.string :url, null: false # canonical: no fragment, no tracking parameters
      t.string :title, null: false
      t.text :description # plain text, truncated; used to match deputies and parties, never shown
      t.datetime :published_at, null: false
      t.timestamps
    end

    add_index :news_articles, :url, unique: true
    add_index :news_articles, :published_at
    add_index :news_articles, %i[source_key published_at]
  end
end
