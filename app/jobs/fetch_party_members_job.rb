# GET /partidos/{id}/membros for one legislature, one page per job. A renamed party is asked under each of its ids
# (`source_id`), and the answers merge.
class FetchPartyMembersJob < ApplicationJob
  include CamaraApi

  # The first legislature whose membership lists we ask for (2003); older ones are too patchy to show.
  EARLIEST = 52
  SPACING = 1.second # half the request budget: there are some 500 lists the first time

  queue_as :default

  # Queues every list never fetched, plus the current legislature's of the seated parties (the others don't change).
  def self.enqueue_all(today: Date.current)
    legislatures = Legislature.where(external_id: EARLIEST.., starts_on: ..today).order(:external_id)
                              .pluck(:external_id)
    return if legislatures.empty?

    fetched = PartyMemberFetch.pluck(:party_id, :source_external_id, :legislature_number).to_set
    calls = Party.under_current_names.order(:id).flat_map do |party|
      wanted = party.all_external_ids.product(legislatures).reject do |source_id, number|
        changing = party.seated? && number == legislatures.last
        !changing && fetched.include?([ party.id, source_id, number ])
      end
      wanted.map { |source_id, number| [ party.external_id, source_id, number ] }
    end
    calls.each_with_index { |arguments, i| set(wait: i * SPACING).perform_later(*arguments) }
  end

  def perform(external_id, source_id, legislature, page = 1)
    party = Party.find_by(external_id: external_id) or return
    body = camara.party_members(source_id, legislature: legislature, page: page)
    PartyImporter.members(party, source_id, legislature, body)
    self.class.perform_later(external_id, source_id, legislature, page + 1) if Camara::Client.next_page?(body)
  end
end
