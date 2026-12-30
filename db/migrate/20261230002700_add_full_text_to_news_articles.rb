class AddFullTextToNewsArticles < ActiveRecord::Migration[8.1]
  def change
    add_column :news_articles, :full_text, :text
  end
end
