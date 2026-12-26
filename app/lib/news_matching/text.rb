module NewsMatching
  # A headline or a summary as words, keeping where each one is, so a match can look at its neighbours.
  class Text
    Token = Data.define(:raw, :norm, :from, :to)

    # A full stop after these doesn't end a sentence.
    ABBREVIATIONS = %w[dep sen dr dra sr sra prof gov min pres ver].freeze

    def self.normalize(word) = ActiveSupport::Inflector.transliterate(word.to_s).downcase

    def self.sentences(value)
      parts = value.to_s.split(/(?<=[.!?…])\s+(?=["“(]?[[:upper:]])/)
      parts.each_with_object([]) do |part, sentences|
        if sentences.any? && ABBREVIATIONS.include?(normalize(sentences.last[/(\p{L}+)\.\z/, 1]))
          sentences.last << " " << part
        else
          sentences << part.dup
        end
      end.map { |sentence| new(sentence) }
    end

    attr_reader :string, :tokens

    def initialize(string)
      @string = string
      @tokens = string.to_enum(:scan, /[[:alnum:]]+(?:['’][[:alnum:]]+)*/).map do
        match = Regexp.last_match
        Token.new(raw: match[0], norm: self.class.normalize(match[0]), from: match.begin(0), to: match.end(0))
      end
    end

    def norms = @norms ||= tokens.map(&:norm)

    # Where the sequence of normalised words appears, as token ranges. The words must follow each other with only
    # spaces, hyphens or a full stop between them: "Maria, Silva" is not "Maria Silva".
    def occurrences(words)
      (0..(tokens.size - words.size)).filter_map do |start|
        range = start..(start + words.size - 1)
        next unless norms[range] == words
        next unless range.each_cons(2).all? { |a, b| gap(a, b).match?(/\A[ \-.'’]*\z/) }

        range
      end
    end

    def slice(range) = string[tokens[range.first].from...tokens[range.last].to]

    def gap(a, b) = string[tokens[a].to...tokens[b].from]

    # Everything written after the range.
    def after(range) = string[tokens[range.last].to..].to_s
  end
end
