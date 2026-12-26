# How names are compared when searching, in Ruby (the Elasticsearch index and every query) and in SQL (the
# generated columns of `deputies`, used by the fallback). Both come from the same lists below, and a spec checks
# they agree. **Changing them needs a migration** that redefines the columns (the index is rebuilt on deploy).
module SearchNormalizer
  ACCENTED = "áàâãäéèêëíìîïóòôõöúùûüçñýÿ"
  PLAIN    = "aaaaaeeeeiiiiooooouuuucnyy"

  # pt-BR spellings of the same sound, applied in order to folded text ("Thiago Souza" and "Tiago Sousa" meet).
  # Patterns must mean the same to Ruby and to PostgreSQL (which has no lookbehind).
  SPELLING_RULES = [
    [ "ph", "f" ],
    [ "th", "t" ],
    [ "chr", "cr" ],
    [ "(^|[^clns])h", "\\1" ],   # a silent h; "ch", "lh", "nh" and "sh" are sounds of their own
    [ "y", "i" ],
    [ "w", "v" ],
    [ "k", "c" ],
    [ "qu(?=[ei])", "c" ],
    [ "z", "s" ],
    [ "([a-z])\\1+", "\\1" ]     # double letters
  ].freeze

  # Words this short (party and state abbreviations, "PP") are left as typed.
  MIN_WORD_LENGTH = 3

  class << self
    # Lowercase, no accents, words separated by single spaces.
    def fold(text)
      text.to_s.unicode_normalize(:nfc).downcase.tr(ACCENTED, PLAIN).gsub(/[^a-z0-9]+/, " ").strip
    end

    # fold, then the spelling rules.
    def call(text)
      SPELLING_RULES.reduce(fold(text)) do |result, (pattern, replacement)|
        result.gsub(Regexp.new(pattern), replacement)
      end
    end

    # What was typed, ready to compare with normalised names.
    def query(text)
      fold(text).split.map { |word| word.length < MIN_WORD_LENGTH ? word : call(word) }.join(" ")
    end

    # SQL equivalents of fold and call over a column expression (never pass user input as `column`).
    def fold_sql(column)
      "btrim(regexp_replace(translate(lower(#{column}), '#{ACCENTED}', '#{PLAIN}'), '[^a-z0-9]+', ' ', 'g'))"
    end

    def call_sql(column)
      SPELLING_RULES.reduce(fold_sql(column)) do |sql, (pattern, replacement)|
        "regexp_replace(#{sql}, '#{pattern}', '#{replacement}', 'g')"
      end
    end
  end
end
