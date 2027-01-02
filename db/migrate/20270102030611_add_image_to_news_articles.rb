class AddImageToNewsArticles < ActiveRecord::Migration[8.1]
  def change
    add_column :news_articles, :image_url, :string
    add_column :news_articles, :image_credit, :string
  end
end
