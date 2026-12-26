# How well NewsClassification does on the hand-labelled articles of data/news_evaluation (docs/news.md). Needs no
# database: the roster it matches against is a snapshot kept next to the articles.
#
# A "link" is what the classifier would store. It is right if the article was labelled as about that deputy or
# party; a labelled "about" that got no link is a miss.
class NewsEvaluation
  DIR = Rails.root.join("data/news_evaluation")
  # A name holding one of these is shared by many people, so easier to get wrong.
  COMMON_SURNAMES = %w[silva santos oliveira souza sousa pereira costa lima ferreira alves rodrigues gomes ribeiro
                       carvalho almeida martins rocha araujo barbosa].freeze

  Score = Data.define(:right, :links, :expected, :found) do
    def precision = (right.fdiv(links) if links.positive?)
    def recall = (found.fdiv(expected) if expected.positive?)
  end

  def initialize(dir: DIR)
    @articles = JSON.parse(File.read(dir.join("articles.json")))
    roster = JSON.parse(File.read(dir.join("roster.json")))
    @people = roster["deputies"].index_by { |deputy| deputy["external_id"] }
    @classification = NewsClassification.new(build_roster(roster))
    @party_ids = roster["parties"].each_with_index.to_h { |party, index| [ index + 1, party["identifier"] ] }
  end

  # { [sample, group] => Score }; group is "party", "one_word", "common_name" or "rare_name".
  def scores
    tallies = Hash.new { |hash, key| hash[key] = Hash.new(0) }
    @articles.each { |article| tally(article, tallies) }
    tallies.to_h { |key, t| [ key, Score.new(t[:right], t[:links], t[:expected], t[:found]) ] }.sort.to_h
  end

  # [article, [kind, id]] of every link the labels say is wrong.
  def wrong_links
    @articles.flat_map do |article|
      (links(article) - labelled(article)).map { |link| [ article, link ] }
    end
  end

  private

  def tally(article, tallies)
    links = links(article)
    wanted = labelled(article)
    links.each do |link|
      t = tallies[[ article["sample"], group(link) ]]
      t[:links] += 1
      t[:right] += 1 if wanted.include?(link)
    end
    wanted.each do |mention|
      t = tallies[[ article["sample"], group(mention) ]]
      t[:expected] += 1
      t[:found] += 1 if links.include?(mention)
    end
  end

  def labelled(article) = article["mentions"].select { |m| m["about"] }.map { |m| [ m["kind"], m["id"] ] }

  def links(article)
    result = @classification.call(title: article["title"], description: article["description"])
    result.deputies.map { |link| [ "deputy", link.id ] } +
      result.parties.map { |link| [ "party", @party_ids.fetch(link.id) ] }
  end

  def group((kind, id))
    return "party" if kind == "party"

    words = NewsMatching::Text.new(@people.fetch(id)["name"]).norms
    return "one_word" if words.size == 1

    words.intersect?(COMMON_SURNAMES) ? "common_name" : "rare_name"
  end

  # Unsaved records: the roster needs no database. Deputies keep the Câmara's id as their id here.
  def build_roster(roster)
    parties = roster["parties"].each_with_index.map do |party, index|
      Party.new(id: index + 1, identifier: party["identifier"], name: party["name"])
    end
    by_identifier = parties.index_by(&:identifier)
    deputies = roster["deputies"].map do |d|
      state = State.new(abbreviation: d["state"], name: d["state_name"]) if d["state"]
      Deputy.new(id: d["external_id"], external_id: d["external_id"], name: d["name"],
                 electoral_name: d["electoral_name"], civil_name: d["civil_name"],
                 party_id: by_identifier[d["party"]]&.id, state: state)
    end
    NewsMatching::Roster.new(deputies: deputies, parties: parties,
                             aliases: YAML.safe_load_file(NewsMatching::Roster::ALIASES))
  end
end
