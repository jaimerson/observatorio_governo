# DeputySearch without Elasticsearch: the same tiers over the generated columns `deputies.search_folded` and
# `search_normalized` (trigram indexed), with pg_trgm similarity standing in for the typo tolerance.
# Queries are reduced to words of [a-z0-9] before they are used in patterns, and are always bound.
class DeputySearchFallback
  # word_similarity of a mistyped word against the name; lower lets unrelated names in.
  TYPO_SIMILARITY = 0.5

  def initialize(query:, state: nil, party: nil)
    @query = query
    @state = state
    @party = party
  end

  # Matching deputies, best first.
  def relation
    return filtered.order(:name) if @query.blank?
    return filtered.none if words.empty?

    exact = all_of(words.map { |word| word_matches("deputies.search_folded", word) })
    variant = variant_condition
    matches = filtered.where([ exact, variant ].compact.join(" OR "))
    return ranked(matches, exact) if matches.exists?

    typo_matches
  end

  private

  def filtered
    scope = Deputy.includes(:party, :state).left_joins(:party, :state)
    scope = scope.where(states: { abbreviation: @state }) if @state
    scope = scope.where(parties: { identifier: @party }) if @party
    scope
  end

  def words = @words ||= SearchNormalizer.fold(@query).split

  def variant_words = @variant_words ||= SearchNormalizer.query(@query).split

  def variant_condition
    return if variant_words.join(" ").length < DeputySearch::MIN_VARIANT_QUERY_LENGTH

    all_of(variant_words.map { |word| word_matches("deputies.search_normalized", word) })
  end

  # A word starts one of the names, the party identifier or the state.
  def word_matches(names_column, word)
    state_name = names_column.end_with?("normalized") ? :call_sql : :fold_sql
    sql([ "#{names_column} ~ :start OR lower(parties.identifier) ~ :start OR lower(states.abbreviation) ~ :start " \
          "OR #{SearchNormalizer.public_send(state_name, 'states.name')} ~ :start", { start: "\\m#{word}" } ])
  end

  def all_of(conditions) = conditions.map { |condition| "COALESCE((#{condition}), FALSE)" }.join(" AND ")

  # Exact matches first; within a tier, names that start with the query, then the most similar.
  def ranked(scope, exact)
    folded = words.join(" ")
    scope.order(
      Arel::Nodes::Case.new.when(Arel.sql(exact)).then(0).else(1),
      Deputy.arel_table[:search_folded].matches("#{folded}%", nil, true).desc,
      similarity(folded, :search_folded).desc,
      :name
    )
  end

  # Words long enough may be mistyped; shorter ones still have to match as they are.
  def typo_matches
    long, short = variant_words.partition { |word| word.length >= DeputySearch::MIN_TYPO_QUERY_LENGTH }
    return filtered.none if long.empty?

    scores = long.map { |word| similarity(word, :search_normalized) }
    scope = scores.reduce(filtered) { |matching, score| matching.where(score.gteq(TYPO_SIMILARITY)) }
    scope = short.reduce(scope) { |matching, word| matching.where(word_matches("deputies.search_normalized", word)) }
    total = scores.reduce { |sum, score| Arel::Nodes::Addition.new(sum, score) }
    scope.order(total.desc, :name)
  end

  def similarity(word, column)
    Arel::Nodes::NamedFunction.new("word_similarity", [ Arel::Nodes.build_quoted(word), Deputy.arel_table[column] ])
  end

  def sql(statement) = Deputy.sanitize_sql_array(statement)
end
