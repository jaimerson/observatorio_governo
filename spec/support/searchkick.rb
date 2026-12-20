# Elasticsearch is only touched by examples tagged `:search` (they need a running
# server: ELASTICSEARCH_URL, default http://localhost:9200). Everywhere else
# indexing callbacks are off, so the rest of the suite stays fast and isolated.
RSpec.configure do |config|
  config.before(:suite) { Searchkick.disable_callbacks }

  # The index is deleted afterwards: DB rows are rolled back after each example, so
  # a leftover index would hold ghosts. With no index, other examples that load a
  # search page take the (deterministic) database fallback.
  config.around(:each, :search) do |example|
    Searchkick.callbacks(:inline) do
      Deputy.reindex # (re)creates an empty index
      example.run
    ensure
      Deputy.search_index.delete if Deputy.search_index.exists?
    end
  end
end

# Makes just-created records searchable.
def refresh_search_index
  Deputy.search_index.refresh
end
