# Every deputy page that belongs in the sitemap, from ONE query: the deputy's own page, and (only
# when there is something on them) the list of bills, the list of spending and the declared assets, each with the time
# its data last changed. Reads only from our database. The sitemap protocol allows 50,000 URLs per
# file and each page is two (one per language), so they are read a file's worth at a time.
class SitemapEntries
  Entry = Data.define(:kind, :deputy, :lastmod)

  PER_FILE = 20_000

  SQL = <<~SQL.squish.freeze
    SELECT d.id, d.name, 'show' AS kind, d.updated_at AS lastmod
      FROM deputies d
    UNION ALL
    SELECT d.id, d.name, 'projects', GREATEST(d.updated_at, MAX(p.updated_at))
      FROM deputies d
      JOIN proposition_authorships a ON a.deputy_id = d.id
      JOIN propositions p ON p.id = a.proposition_id AND p.type_code IN (:project_types)
     GROUP BY d.id
    UNION ALL
    SELECT d.id, d.name, 'expenses', MAX(m.updated_at)
      FROM deputies d
      JOIN expense_months m ON m.deputy_id = d.id AND m.fetched_at IS NOT NULL
     GROUP BY d.id
    UNION ALL
    SELECT d.id, d.name, 'assets', GREATEST(MAX(c.updated_at), MAX(a.imported_at))
      FROM deputies d
      JOIN candidacies c ON c.deputy_id = d.id AND c.assets_total_cents IS NOT NULL
      LEFT JOIN declared_assets a ON a.candidacy_id = c.id
     GROUP BY d.id
  SQL

  # [Entry(kind: "show" | "projects" | "expenses" | "assets", deputy: Deputy (id and name only), lastmod: Time)]
  # of the sitemap file `number`, from 1.
  def self.call(number = 1)
    page = "#{SQL} ORDER BY id, kind LIMIT :limit OFFSET :offset"
    select(page, limit: PER_FILE, offset: (number - 1) * PER_FILE).map do |id, name, kind, lastmod|
      Entry.new(kind: kind, deputy: Deputy.new(id: id, name: name), lastmod: lastmod)
    end
  end

  # How many files the entries take.
  def self.files = select("SELECT COUNT(*) FROM (#{SQL}) entries").first.fdiv(PER_FILE).ceil

  def self.select(sql, binds = {})
    sql = ActiveRecord::Base.sanitize_sql_array([ sql, { project_types: Proposition::PROJECT_TYPES, **binds } ])
    ActiveRecord::Base.connection.select_all(sql).cast_values
  end
  private_class_method :select
end
