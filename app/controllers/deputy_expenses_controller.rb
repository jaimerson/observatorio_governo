# The documents behind a deputy's spending figure, month by month. Reads only from our database.
class DeputyExpensesController < ApplicationController
  def index
    @deputy = Deputy.find(params[:deputy_id])
    @months = @deputy.expense_months.fetched.newest_first.to_a
    @month = @months.find { |m| [ m.year, m.month ] == [ params[:ano].to_i, params[:mes].to_i ] } || @months.first
    return unless @month

    @expenses = Paginated.new(@month.expenses.order(issued_on: :desc, id: :desc), page: params[:pagina], per_page: 30)
    @chart = ExpenseChart.new(@months, selected: @month)
    position = @months.index(@month)
    @newer = @months[position - 1] if position.positive?
    @older = @months[position + 1]
  end
end
