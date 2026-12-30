class AddHeadlineOnlyToNewsArticles < ActiveRecord::Migration[8.1]
  def change
    add_column :news_articles, :headline_only, :boolean, default: false, null: false
  end
end
