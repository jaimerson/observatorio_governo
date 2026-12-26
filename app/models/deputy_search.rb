# Searches deputies by name or party identifier (plus state and party filters).
#
# Matches come in tiers, the same in Elasticsearch and in the Postgres fallback (DeputySearchFallback, used when
# Elasticsearch is unreachable):
#   1. words that start like the query's, ignoring case and accents;
#   2. then the same ignoring pt-BR spelling variants too (SearchNormalizer: "Nicolas" finds "Nikolas");
#   3. only when neither finds anything, one-letter typos.
class DeputySearch
  PER_PAGE = 24
  SUGGESTIONS = 8
  MIN_TYPO_QUERY_LENGTH = 4
  # Spelling variants are not guessed from less than this ("PL" must not become something else).
  MIN_VARIANT_QUERY_LENGTH = 3
  # More than every deputy there will ever be in the table, within Elasticsearch's result window.
  MAX_MATCHES = 10_000
  # The list is alphabetical. A search ranks by relevance, then those in office, then by name.
  # unmapped_type: an index built before the fields existed (it is rebuilt at the end of the deploy), which `name`
  # still orders.
  ALPHABETICAL = { sort_name: { order: :asc, unmapped_type: "keyword" },
                   sort_id: { order: :asc, unmapped_type: "long" }, name: :asc }.freeze
  RELEVANCE = { _score: :desc, in_office: { order: :desc, unmapped_type: "boolean" } }.merge(ALPHABETICAL).freeze
  # name/electoral_name matter most, then party, then state; search_text lets a query mix attributes ("maria PT").
  FIELDS = %w[name^10 electoral_name^10 party_identifier^6 state_abbreviation^3 search_text].freeze
  VARIANT_FIELDS = %w[search_variants].freeze
  # One edit in words of four letters or more, none in shorter ones.
  TYPOS = { edit_distance: "AUTO:4,100", prefix_length: 1, max_expansions: 50 }.freeze
  SEARCH_ERRORS = [ Faraday::Error, Searchkick::Error, Elastic::Transport::Transport::Error ].freeze

  Page = Struct.new(:deputies, :total, :page, :per_page, keyword_init: true) do
    def total_pages = [ (total.to_f / per_page).ceil, 1 ].max
    def prev_page = page > 1 ? page - 1 : nil
    def next_page = page < total_pages ? page + 1 : nil
  end

  attr_reader :query, :state, :party

  # state: a UF abbreviation ("SP"); party: a party identifier ("PT").
  def initialize(query: nil, state: nil, party: nil, page: 1)
    @query = query.to_s.strip.first(100)
    @state = state.to_s.strip.upcase.presence
    @party = party.to_s.strip.presence
    @page = [ page.to_i, 1 ].max
  end

  def results
    @results ||= search_elasticsearch
  rescue *SEARCH_ERRORS => e
    IssueReporter.warn("DeputySearch: falling back to SQL (#{e.class}: #{e.message})", fingerprint: "search-fallback")
    @results = search_sql
  end

  # Autocomplete: the same tiers as the results page, capped.
  def self.suggest(query, limit: SUGGESTIONS)
    query = query.to_s.strip.first(100)
    return [] if query.blank?

    new(query: query).suggestions(limit)
  end

  def suggestions(limit)
    load_deputies(matching_ids(limit).first(limit))
  rescue *SEARCH_ERRORS => e
    IssueReporter.warn("DeputySearch.suggest: falling back to SQL (#{e.class}: #{e.message})",
                         fingerprint: "search-fallback")
    fallback.relation.limit(limit).to_a
  end

  # Params that reproduce this search, for building links.
  def to_params
    { q: query.presence, uf: state, partido: party }.compact
  end

  private

  def search_elasticsearch
    return everyone if query.blank?

    ids = matching_ids(MAX_MATCHES)
    page_of(load_deputies(ids.slice((@page - 1) * PER_PAGE, PER_PAGE).to_a), ids.size)
  end

  def everyone
    hits = Deputy.search("*", where: filters, order: ALPHABETICAL, page: @page, per_page: PER_PAGE,
                              includes: %i[party state])
    page_of(hits.to_a, hits.total_count)
  end

  # Ids of the matches, best tier first. A tier is only asked while there is room for more.
  def matching_ids(limit)
    ids = search_ids(query, FIELDS, limit)

    variant = SearchNormalizer.query(query)
    ids |= search_ids(variant, VARIANT_FIELDS, limit) if ids.size < limit && variant.length >= MIN_VARIANT_QUERY_LENGTH

    ids = search_ids(variant, VARIANT_FIELDS, limit, misspellings: TYPOS) if ids.empty? && typos_allowed?
    ids
  end

  def typos_allowed? = SearchNormalizer.fold(query).length >= MIN_TYPO_QUERY_LENGTH

  def search_ids(term, fields, limit, misspellings: false)
    Deputy.search(term, fields: fields, match: :word_start, where: filters, misspellings: misspellings,
                        order: RELEVANCE, limit: limit, load: false, select: false)
          .hits.map { |hit| hit["_id"].to_i }
  end

  def filters
    { state_abbreviation: state, party_identifier: party }.compact
  end

  # In the order of the ids; one still indexed but gone from the database is skipped.
  def load_deputies(ids)
    Deputy.includes(:party, :state).where(id: ids).index_by(&:id).values_at(*ids).compact
  end

  def page_of(deputies, total) = Page.new(deputies: deputies, total: total, page: @page, per_page: PER_PAGE)

  def fallback = DeputySearchFallback.new(query: query, state: state, party: party)

  def search_sql
    scope = fallback.relation
    page_of(scope.offset((@page - 1) * PER_PAGE).limit(PER_PAGE).to_a, scope.count(:all))
  end
end
