# Searches deputies by name or party identifier (plus state and party filters).
# Elasticsearch ranks by relevance; if it is unreachable, falls back to a plain
# Postgres query so the site keeps working (just without ranking and typo tolerance).
# TODO(#6): make that fallback use Postgres full-text search with pg_trgm.
class DeputySearch
  PER_PAGE = 24
  SUGGESTIONS = 8
  MIN_TYPO_QUERY_LENGTH = 4
  # name/electoral_name matter most, then party, then state; search_text lets a
  # query mix attributes ("maria PT").
  # The list is alphabetical. A search ranks by relevance, then those in office, then by name.
  # unmapped_type: an index built before the fields existed (it is rebuilt at the end of the deploy), which `name`
  # still orders.
  ALPHABETICAL = { sort_name: { order: :asc, unmapped_type: "keyword" },
                   sort_id: { order: :asc, unmapped_type: "long" }, name: :asc }.freeze
  RELEVANCE = { _score: :desc, in_office: { order: :desc, unmapped_type: "boolean" } }.merge(ALPHABETICAL).freeze
  FIELDS = %w[name^10 electoral_name^10 party_identifier^6 state_abbreviation^3 search_text].freeze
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
    search_sql
  end

  # Autocomplete: prefix matches only (no typo tolerance), best matches first.
  def self.suggest(query, limit: SUGGESTIONS)
    query = query.to_s.strip.first(100)
    return [] if query.blank?

    Deputy.search(query, fields: FIELDS, match: :word_start, misspellings: false,
                         order: RELEVANCE,
                         limit: limit, includes: %i[party state]).to_a
  rescue *SEARCH_ERRORS => e
    IssueReporter.warn("DeputySearch.suggest: falling back to SQL (#{e.class}: #{e.message})",
                         fingerprint: "search-fallback")
    new(query: query).send(:sql_scope).limit(limit).to_a
  end

  # Params that reproduce this search, for building links.
  def to_params
    { q: query.presence, uf: state, partido: party }.compact
  end

  private

  def search_elasticsearch
    where = {}
    where[:state_abbreviation] = state if state
    where[:party_identifier] = party if party

    hits = Deputy.search(
      query.presence || "*",
      fields: FIELDS, match: :word_start, where: where,
      misspellings: misspellings,
      order: query.present? ? RELEVANCE : ALPHABETICAL,
      page: @page, per_page: PER_PAGE, includes: %i[party state]
    )
    Page.new(deputies: hits.to_a, total: hits.total_count, page: @page, per_page: PER_PAGE)
  end

  # Typo tolerance is a last resort: only when nothing matches exactly, and never
  # for very short queries ("PL" must not match "PT").
  def misspellings
    query.length >= MIN_TYPO_QUERY_LENGTH ? { below: 1, edit_distance: 1 } : false
  end

  def search_sql
    scope = sql_scope
    Page.new(deputies: scope.offset((@page - 1) * PER_PAGE).limit(PER_PAGE).to_a,
             total: scope.count, page: @page, per_page: PER_PAGE)
  end

  def sql_scope
    scope = Deputy.includes(:party, :state).left_joins(:party, :state)
    scope = scope.order(Deputy.in_office_first) if query.present? # the database has no relevance to rank by
    scope = scope.order(Deputy::NAME_ORDER, :id)
    scope = scope.where(states: { abbreviation: state }) if state
    scope = scope.where(parties: { identifier: party }) if party
    return scope if query.blank?

    like = "%#{Deputy.sanitize_sql_like(query)}%"
    scope.where("deputies.name ILIKE :q OR deputies.electoral_name ILIKE :q OR parties.identifier ILIKE :q", q: like)
  end
end
