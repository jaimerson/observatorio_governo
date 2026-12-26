# Decides who an article is about, by rules (NewsMatching). Only links at or above THRESHOLD are stored.
# Bump VERSION when the rules or config/news_aliases.yml change, then `rails news:reclassify`.
class NewsClassification
  VERSION = "rules-1".freeze
  THRESHOLD = 0.7

  Link = Data.define(:id, :score, :text)
  Result = Data.define(:deputies, :parties) do
    def empty? = deputies.empty? && parties.empty?
  end

  def initialize(roster = NewsMatching::Roster.load)
    @roster = roster
    @deputies = NewsMatching::Deputies.new(roster)
    @parties = NewsMatching::Parties.new(roster)
  end

  # Is there anyone to match? Without deputies (not fetched yet) nothing may be thrown away.
  def ready? = !@roster.empty?

  def call(title:, description:)
    headline = NewsMatching::Text.sentences(title)
    summary = NewsMatching::Text.sentences(description)
    Result.new(deputies: links(@deputies.call(headline + summary)),
               parties: links(@parties.call(headline, summary)))
  end

  private

  def links(matches)
    matches.filter_map { |id, match| Link.new(id, match.score, match.text.truncate(100)) if match.score >= THRESHOLD }
  end
end
