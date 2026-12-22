# GET /proposicoes?idDeputadoAutor=...: the bills a deputy authored, one page per job.
class FetchDeputyPropositionsJob < ApplicationJob
  include CamaraApi
  include StatsChained

  queue_as :default

  def perform(deputy_external_id, page = 1, chain_deputy: nil, chain_window: nil)
    deputy = Deputy.find_by!(external_id: deputy_external_id)
    body = camara.deputy_propositions(deputy_external_id, page: page)
    PropositionImporter.listing(deputy, body)

    if Camara::Client.next_page?(body)
      self.class.perform_later(deputy_external_id, page + 1, chain_deputy: chain_deputy, chain_window: chain_window)
    else
      deputy.update_columns(propositions_fetched_at: Time.current)
      continue_chain(chain_deputy, chain_window)
    end
  end
end
