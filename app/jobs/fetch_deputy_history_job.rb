# GET /deputados/{id}/historico: when the deputy was in office.
class FetchDeputyHistoryJob < ApplicationJob
  include CamaraApi
  include StatsChained

  queue_as :default

  # `tries_left`: for the one-off refetch (a data migration), which nothing else would queue again.
  def give_up(error)
    tries = chain_options[:tries_left].to_i
    return super unless tries.positive?

    self.class.set(wait: 1.day).perform_later(arguments.first, tries_left: tries - 1)
  end

  def perform(external_id, chain_deputy: nil, chain_window: nil, tries_left: 0)
    OfficePeriodImporter.history(Deputy.find_by!(external_id: external_id), camara.deputy_history(external_id))
    continue_chain(chain_deputy, chain_window)
  end
end
