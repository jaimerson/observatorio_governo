# Everything the spending page shows (a deputy's documents for one month, the month chart and the
# neighbouring months), built from the whitelisted request params (ano, mes, pagina) so the
# controller and view deal with one object. Reads only from our database.
class DeputyExpensesViewModel
  PER_PAGE = 30

  attr_reader :deputy

  def initialize(deputy, params)
    @deputy = deputy
    @params = params
  end

  # Months with spending fetched, newest first.
  def months = @months ||= deputy.expense_months.fetched.newest_first.to_a

  # The month asked for, or the newest one we have.
  def month
    @month ||= months.find { |m| [ m.year, m.month ] == [ params[:ano].to_i, params[:mes].to_i ] } || months.first
  end

  def empty? = month.nil?

  def expenses
    @expenses ||= Paginated.new(month.expenses.order(issued_on: :desc, id: :desc), page: params[:pagina],
                                                                                   per_page: PER_PAGE)
  end

  def chart = @chart ||= ExpenseChart.new(months, selected: month)

  def newer = (months[position - 1] if position.positive?)
  def older = months[position + 1]

  private

  attr_reader :params

  def position = months.index(month)
end
