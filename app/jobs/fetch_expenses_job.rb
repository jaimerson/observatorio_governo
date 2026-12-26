# GET /deputados/{id}/despesas for one month, one page per job.
class FetchExpensesJob < ApplicationJob
  include CamaraApi
  include StatsChained

  queue_as :default

  # A month the API cannot answer (it times out for some) is that month's problem: it is marked
  # failed, left alone for a while (ExpensePlan::RETRY_FAILED_AFTER), and the deputy's other
  # months carry on.
  def give_up(error)
    year, month = arguments[1], arguments[2]
    deputy = Deputy.find_by(external_id: arguments[0])
    return super unless deputy

    expense_month = ExpenseMonth.find_or_initialize_by(deputy: deputy, year: year, month: month)
    expense_month.update!(failed_at: Time.current, failures: expense_month.failures + 1)
    IssueReporter.warn("expenses month gave up deputy=#{deputy.external_id} month=#{month}-#{year} " \
                       "error=#{error.class}", fingerprint: "expenses-month-gave-up")
    (chained_deputy ? StatsChain.advance(chained_deputy, scope: chained_scope) : nil)
  end

  def perform(deputy_external_id, year, month, page = 1, chain_deputy: nil, chain_window: nil)
    deputy = Deputy.find_by!(external_id: deputy_external_id)
    body = camara.deputy_expenses(deputy_external_id, year: year, month: month, page: page,
                                                      legislature: Legislature.external_id_on(Date.new(year, month, 1)))
    ExpenseImporter.page(deputy, year, month, page, body)

    if Camara::Client.next_page?(body)
      self.class.perform_later(deputy_external_id, year, month, page + 1, chain_deputy: chain_deputy,
                                                                          chain_window: chain_window)
    else
      continue_chain(chain_deputy, chain_window)
    end
  end
end
