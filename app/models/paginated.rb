# One page of a relation, for the list pages (the deputies search has its own, in DeputySearch).
class Paginated
  PER_PAGE = 20

  attr_reader :page, :total, :per_page

  # `total`: pass it when already known, to save the count.
  def initialize(scope, page:, per_page: PER_PAGE, total: nil)
    @per_page = per_page
    @total = total || scope.count
    @page = [ [ page.to_i, 1 ].max, total_pages ].min
    @scope = scope.offset((@page - 1) * per_page).limit(per_page)
  end

  def records = @scope
  def total_pages = [ (total.to_f / per_page).ceil, 1 ].max
  def prev_page = (page - 1 if page > 1)
  def next_page = (page + 1 if page < total_pages)
end
