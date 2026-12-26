# For the search fallback when Elasticsearch is down: the deputy's names folded (lowercase, no accents) and
# normalised for pt-BR spelling, kept by Postgres on every write and indexed by trigram. The expressions are
# SearchNormalizer's (a spec checks they agree); changing its rules needs a new migration like this one.
class AddSearchColumnsToDeputies < ActiveRecord::Migration[8.1]
  def change
    enable_extension "pg_trgm"

    add_column :deputies, :search_folded, :virtual, type: :text, stored: true, as: <<~'SQL'.squish
      btrim(regexp_replace(translate(lower(coalesce(name, '') || ' ' || coalesce(electoral_name, '')), 'áàâãäéèêëíìîïóòôõöúùûüçñýÿ', 'aaaaaeeeeiiiiooooouuuucnyy'), '[^a-z0-9]+', ' ', 'g'))
    SQL
    add_column :deputies, :search_normalized, :virtual, type: :text, stored: true, as: <<~'SQL'.squish
      regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(btrim(regexp_replace(translate(lower(coalesce(name, '') || ' ' || coalesce(electoral_name, '')), 'áàâãäéèêëíìîïóòôõöúùûüçñýÿ', 'aaaaaeeeeiiiiooooouuuucnyy'), '[^a-z0-9]+', ' ', 'g')), 'ph', 'f', 'g'), 'th', 't', 'g'), 'chr', 'cr', 'g'), '(^|[^clns])h', '\1', 'g'), 'y', 'i', 'g'), 'w', 'v', 'g'), 'k', 'c', 'g'), 'qu(?=[ei])', 'c', 'g'), 'z', 's', 'g'), '([a-z])\1+', '\1', 'g')
    SQL

    add_index :deputies, :search_folded, using: :gin, opclass: :gin_trgm_ops
    add_index :deputies, :search_normalized, using: :gin, opclass: :gin_trgm_ops
  end
end
