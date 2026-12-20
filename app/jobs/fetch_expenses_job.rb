# GET /deputados/{id}/despesas for one month, one page per job.
class FetchExpensesJob < ApplicationJob
  include CamaraApi
  include StatsChained

  queue_as :default

  def perform(deputy_external_id, year, month, page = 1, chain_deputy: nil, chain_window: nil)
    deputy = Deputy.find_by!(external_id: deputy_external_id)
    body = camara.deputy_expenses(deputy_external_id, year: year, month: month, page: page,
                                  legislature: Legislature.external_id_on(Date.new(year, month, 1)))
    ExpenseImporter.page(deputy, year, month, page, body)

    if Camara::Client.next_page?(body)
      self.class.perform_later(deputy_external_id, year, month, page + 1, chain_deputy: chain_deputy, chain_window: chain_window)
    else
      continue_chain(chain_deputy, chain_window)
    end
  end
end
