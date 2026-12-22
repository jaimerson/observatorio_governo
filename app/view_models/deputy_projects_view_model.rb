# Everything the bills page shows (a deputy's authored bills, optionally only the approved ones, for
# this legislature or all time), built from the whitelisted request params (filtro, periodo,
# pagina) so the controller and view deal with one object. Reads only from our database.
class DeputyProjectsViewModel
  attr_reader :deputy

  def initialize(deputy, params)
    @deputy = deputy
    @params = params
  end

  def approved_only? = params[:filtro] == "aprovados"
  def all_time? = params[:periodo] == "todos"
  def legislature = @legislature ||= Legislature.current

  # The page of bills, newest first.
  def bills = @bills ||= Paginated.new(scope.order(presented_on: :desc, id: :desc), page: params[:pagina])

  # How many of the listed bills have no status yet.
  def unchecked = scope.where(status_fetched_at: nil).count

  private

  attr_reader :params

  def scope
    @scope ||= begin
      bills = deputy.propositions.projects
      bills = bills.presented_between(legislature.period) if legislature && !all_time?
      approved_only? ? bills.approved : bills
    end
  end
end
