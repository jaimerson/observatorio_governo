# Which deputies and parties each news article is about (NewsClassification), the flags to hide a wrong one, and
# the fingerprints of the articles that turned out to be about nobody, so they aren't taken in again.
class CreateNewsMentions < ActiveRecord::Migration[8.1]
  def change
    add_column :news_articles, :classified_at, :datetime
    add_column :news_articles, :hidden_at, :datetime
    add_index :news_articles, :id, where: "classified_at IS NULL", name: "index_news_articles_unclassified"

    { deputy: :deputies, party: :parties }.each do |name, table|
      create_table :"#{name}_news_articles" do |t|
        t.references name, null: false, foreign_key: { to_table: table, on_delete: :cascade }, index: false
        t.references :news_article, null: false, foreign_key: { on_delete: :cascade }
        t.float :score, null: false
        t.string :classifier_version, null: false
        t.string :matched_text, null: false # what in the headline or summary made the link
        t.datetime :hidden_at
        t.timestamps
      end
      add_index :"#{name}_news_articles", [ :"#{name}_id", :news_article_id ], unique: true
    end

    create_table :news_skipped_urls do |t|
      t.string :url_digest, null: false
      t.datetime :created_at, null: false
    end
    add_index :news_skipped_urls, :url_digest, unique: true
  end
end
