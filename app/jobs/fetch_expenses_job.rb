# GET /deputados/{id}/despesas for one month, one page per job. Only the month's total is kept.
class FetchExpensesJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform(deputy_external_id, year, month, page = 1)
    deputy = Deputy.find_by!(external_id: deputy_external_id)
    body = camara.deputy_expenses(deputy_external_id, year: year, month: month, page: page)
    ExpenseImporter.page(deputy, year, month, page, body)

    self.class.perform_later(deputy_external_id, year, month, page + 1) if Camara::Client.next_page?(body)
  end
end
