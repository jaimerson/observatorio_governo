class AddFullTextUrlToPropositions < ActiveRecord::Migration[8.1]
  def up
    # urlInteiroTeor from GET /proposicoes/{id}: the bill's full text on camara.leg.br
    add_column :propositions, :full_text_url, :string
    # Statuses fetched before this column existed have no link: check those bills again.
    execute "UPDATE propositions SET status_fetched_at = NULL WHERE status_fetched_at IS NOT NULL"
  end

  def down
    remove_column :propositions, :full_text_url
  end
end
