# A page of bills with year and type filters, for the pages of a group of deputies (a party, a state).
# `scope` is the group's bills; `year` and `type` come from the request and only count when the group has such bills.
class BillList
  def initialize(scope, year: nil, type: nil, page: nil)
    @scope = scope
    @year_param = year.to_s
    @type_param = type.to_s
    @page = page
  end

  def years = @years ||= @scope.distinct.pluck(:year).compact.sort.reverse
  def types = @types ||= @scope.distinct.pluck(:type_code).sort
  def year = Integer(@year_param, 10, exception: false).presence_in(years)
  def type = @type_param.presence_in(types)

  def bills
    @bills ||= begin
      scope = @scope
      scope = scope.where(year: year) if year
      scope = scope.where(type_code: type) if type
      Paginated.new(scope.order(presented_on: :desc, id: :desc), page: @page)
    end
  end

  # The filters to keep while paging.
  def query = { ano: year, tipo: type }.compact
end
