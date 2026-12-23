# Rebuilds the search index of each searchable model: Searchkick builds a new timestamped index with
# our mapping, fills it, then swaps the alias and drops the old one, so search keeps working throughout
# and a failure leaves the old index serving. Runs at the end of every deploy (after the data migrations),
# which is why those never reindex: this picks up whatever they changed, and any change to the Searchkick
# options or `search_data`. It also replaces an index Elasticsearch auto-created when a document arrived
# first (plain name, guessed mappings: sorting on `name` fails).
module SearchIndexer
  MODELS = [ Deputy ].freeze

  def self.rebuild
    MODELS.each do |model|
      Rails.logger.info("Rebuilding the #{model.name} search index")
      model.reindex
    end
  rescue *DeputySearch::SEARCH_ERRORS => e
    IssueReporter.warn("Could not rebuild the search index (#{e.class}: #{e.message}); using the SQL fallback",
                       fingerprint: "search-index-unavailable")
  end
end
