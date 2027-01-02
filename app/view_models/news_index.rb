# The stored articles of the listed outlets, newest first. Built from the whitelisted params (antes). Pages are cut
# after an article rather than numbered: articles keep arriving at the top, and numbers would repeat some.
class NewsIndex
  PER_PAGE = 30
  # What the page shows. full_text is left in the database: it must never reach a reader.
  COLUMNS = %i[id source_key url title description headline_only published_at image_url image_credit].freeze

  def initialize(params)
    @after = params[:antes].to_s[/\A\d{1,18}\z/]
  end

  def articles = page.first(PER_PAGE)

  # What `antes` must be to get the following page; nil on the last one.
  def next_cursor = (articles.last.id if page.size > PER_PAGE)

  private

  def page = @page ||= scope.select(COLUMNS).order(published_at: :desc, id: :desc).limit(PER_PAGE + 1).to_a

  def scope
    listed = NewsArticle.where(source_key: NewsSource.all.map(&:key))
    last = @after && NewsArticle.find_by(id: @after)
    return listed unless last

    listed.where("(published_at, id) < (?, ?)", last.published_at, last.id)
  end
end
