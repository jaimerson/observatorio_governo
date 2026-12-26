module NewsMatching
  # Which parties a story is about. Most mentions are incidental ("o deputado Fulano, do PL"): a party is linked
  # only when it is the subject, as a collective ("a bancada do PT") or in the headline.
  class Parties
    Match = Data.define(:score, :text)

    # Right before the party: it is the party itself that is talked about.
    COLLECTIVE = %w[partido sigla legenda bancada diretorio executiva federacao].freeze
    # "deputado do PL", "líder do PT": about the person.
    PEOPLE = %w[deputado deputada senador senadora vereador vereadora prefeito prefeita governador governadora
                ministro ministra lider presidente vice parlamentar pre candidato candidata].freeze
    ARTICLES = %w[do da no na o a ao pelo pela de].freeze

    def initialize(roster)
      @roster = roster
    end

    # { party_id => Match }
    def call(title_sentences, other_sentences)
      @roster.groups.filter_map do |group|
        in_title = title_sentences.flat_map { |sentence| mentions(sentence, group) }
        elsewhere = other_sentences.flat_map { |sentence| mentions(sentence, group) }
        match = judge(in_title, elsewhere)
        [ group.id, match ] if match
      end.to_h
    end

    private

    def judge(in_title, elsewhere)
      subjects = (in_title + elsewhere).reject { |kind, _| kind == :incidental }
      return if subjects.empty?

      score = if in_title.any? { |kind, _| kind != :incidental } then 0.9
      elsif subjects.any? { |kind, _| kind == :collective } then 0.8
      elsif subjects.size >= 2 then 0.75
      else 0.5
      end
      Match.new(score, subjects.first.last)
    end

    # [[:collective | :plain | :incidental, text]]
    def mentions(sentence, group)
      ranges = group.forms.flat_map { |form| exact(sentence, form) }
      ranges += sentence.occurrences(group.name) if group.name.size > 1
      ranges.uniq(&:first).filter_map do |range|
        kind = kind_of(sentence, range)
        next if group.ambiguous && kind == :plain && range.size == 1

        [ kind, sentence.slice(range) ]
      end
    end

    # The party's own spelling, case and accents included: "NOVO" and "Novo", never "novo".
    def exact(sentence, form)
      words = Text.new(form)
      sentence.occurrences(words.norms).select { |range| sentence.slice(range) == form }
    end

    def kind_of(sentence, range)
      before = sentence.norms[[ range.first - 5, 0 ].max...range.first]
      after = sentence.after(range)
      preceding = sentence.string[0...sentence.tokens[range.first].from]
      return :incidental if preceding.match?(/[(\/\-–]\s*\z/) || after.match?(%r{\A\s*[-–/][A-Z]{2}\b})
      return :incidental if preceding.match?(/,\s*d[oa]\s+\z/)
      # "PL 1234" and "o PL das apostas" are bills.
      return :incidental if sentence.slice(range) == "PL" && after.match?(/\A\s*(\d|d[aeo]s?\b|que\b|antifac)/i)

      trimmed = before.reverse.drop_while { |word| ARTICLES.include?(word) }
      if COLLECTIVE.include?(trimmed.first)
        # "líder da federação Psol-Rede" is still about a person.
        holder = trimmed.drop(1).drop_while { |word| ARTICLES.include?(word) }.first
        return PEOPLE.include?(holder) ? :incidental : :collective
      end
      return :incidental if before.any? && ARTICLES.include?(before.last) && PEOPLE.include?(trimmed.first)

      :plain
    end
  end
end
