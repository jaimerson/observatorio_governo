module NewsMatching
  # Which deputies a set of sentences is about, and how sure we are. A name alone is rarely enough: homonyms are
  # common (senators, councillors, private people), so the score depends on what surrounds it. Precision first:
  # linking the wrong person to a story is worse than missing one.
  class Deputies
    Match = Data.define(:score, :text, :rejects)

    TITLES = %w[deputado deputada dep].freeze
    # Another office right before the name: most likely someone else.
    OTHER_OFFICES = %w[senador senadora sen vereador vereadora prefeito prefeita governador governadora].freeze
    CONTEXT_WORDS = %w[deputado deputada deputados deputadas dep parlamentar parlamentares camara bancada lider].freeze
    PARTICLES = %w[da de do dos das e].freeze
    # Following a name, these make it somebody else's (a son, a grandson).
    SUFFIXES = %w[filho junior jr neto sobrinho].freeze
    UFS = %w[AC AL AP AM BA CE DF ES GO MA MT MS MG PA PB PR PE PI RJ RN RS RO RR SC SP SE TO].freeze

    def initialize(roster)
      @roster = roster
    end

    # { deputy_id => Match } with the best score found, over all sentences.
    def call(sentences)
      found = Hash.new { |hash, key| hash[key] = [] }
      sentences.each do |sentence|
        longest_names(sentence).each do |range, words, people|
          people.each { |person| found[person.id] << judge(sentence, sentences, range, words, person, people) }
        end
      end
      found.filter_map { |id, matches| [ id, best(matches) ] if best(matches) }.to_h
    end

    private

    # A "(PSB-CE)" that contradicts the deputy says this article's person is someone else, unless the article also
    # says clearly that it is our deputy.
    def best(matches)
      top = matches.reject(&:rejects).max_by(&:score)
      return if top.nil? || (matches.any?(&:rejects) && top.score < 0.9)

      top
    end

    # Name occurrences, a longer name winning over a shorter one inside it.
    def longest_names(sentence)
      all = @roster.by_name.flat_map do |words, people|
        sentence.occurrences(words).map { |range| [ range, words, people ] }
      end
      taken = []
      all.sort_by { |range, _, _| -range.size }.select do |range, _, _|
        next false if taken.any? { |other| other != range && other.cover?(range.first) | range.cover?(other.first) }

        taken << range
      end
    end

    def judge(sentence, sentences, range, words, person, namesakes)
      text = sentence.slice(range)
      return Match.new(0.0, text, false) unless proper_name?(sentence, range) && !someone_else?(sentence, range, words)

      party, uf = parenthesis(sentence.after(range))
      return Match.new(0.0, text, true) if uf && person.state_abbreviation && uf != person.state_abbreviation

      same_party = party && party_of?(person, party)
      score = score_for(sentence, sentences, range, words, person, same_party: same_party, uf: uf)
      score = [ score, 0.5 ].min if party && !same_party
      score = 0.3 if namesakes.size > 1 && !(uf || same_party)
      Match.new(score, text, false)
    end

    def score_for(sentence, sentences, range, words, person, same_party:, uf:)
      titled = title_before(sentence, range)
      return 0.1 if titled == :other
      return 0.95 if same_party

      single = words.size == 1
      return 0.3 if single && titled != :deputy
      return single ? 0.8 : 0.95 if titled == :deputy
      return 0.9 if uf
      return 0.85 if context?(sentence, person)
      sentences.any? { |other| context?(other, person) } ? 0.75 : 0.5
    end

    # Capitalised, as names are.
    def proper_name?(sentence, range)
      range.all? do |index|
        token = sentence.tokens[index]
        PARTICLES.include?(token.norm) || token.raw.match?(/\A[[:upper:]]/)
      end
    end

    # "João Bacelar" is not our "Bacelar", nor is "Fulano Filho" our "Fulano".
    def someone_else?(sentence, range, words)
      following = sentence.tokens[range.last + 1]
      return true if following && SUFFIXES.include?(following.norm) && sentence.gap(range.last, range.last + 1) == " "

      return false unless words.size == 1 && range.first.positive?

      previous = sentence.tokens[range.first - 1]
      previous.raw.match?(/\A[[:upper:]]/) && sentence.gap(range.first - 1, range.first) == " " &&
        !TITLES.include?(previous.norm) && !OTHER_OFFICES.include?(previous.norm)
    end

    # :deputy, :other (another office, or a former or state deputy) or nil.
    def title_before(sentence, range)
      before = sentence.norms[[ range.first - 3, 0 ].max...range.first]
      return :other if OTHER_OFFICES.include?(before.last)
      return :other if before.each_cons(2).any? { |a, b| a == "ex" && (TITLES + OTHER_OFFICES).include?(b) }
      return :other if before.last(2) in [ "deputado" | "deputada", "estadual" ]

      before.pop if before.last == "federal"
      :deputy if TITLES.include?(before.last)
    end

    # "(PT-SP)", "(PT/SP)", "(PT)" or "(SP)" right after the name: [party, uf].
    def parenthesis(after)
      inside = after[/\A\s*\(([^()]{2,30})\)/, 1] or return [ nil, nil ]

      party, uf = inside.split(%r{\s*[-–/]\s*}, 2)
      return [ nil, party ] if uf.nil? && UFS.include?(party)

      [ party, (uf if UFS.include?(uf)) ]
    end

    def party_of?(person, written)
      group = @roster.group_of(person.party_id) or return false

      wanted = Text.new(written).norms
      wanted == group.name || group.forms.any? { |form| Text.new(form).norms == wanted }
    end

    def context?(sentence, person)
      return true if (sentence.norms & CONTEXT_WORDS).any?
      return true if person.state_name && sentence.occurrences(person.state_name).any?

      forms = @roster.group_of(person.party_id)&.forms.to_a
      sentence.tokens.any? { |token| forms.include?(token.raw) || token.raw == person.state_abbreviation }
    end
  end
end
