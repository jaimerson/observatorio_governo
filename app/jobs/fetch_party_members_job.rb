# GET /partidos/{id}/membros for one legislature, one page per job. A renamed party is asked under each of its ids
# (`source_id`), and the answers merge.
class FetchPartyMembersJob < ApplicationJob
  include CamaraApi

  # The first legislature whose membership lists we ask for (2003); older ones are too patchy to show.
  EARLIEST = 52
  SPACING = 0.5.seconds

  queue_as :default

  # Queues every party's lists: all legislatures the first time for a party, only the current one after that (past
  # ones don't change).
  def self.enqueue_all(today: Date.current)
    legislatures = Legislature.where(external_id: EARLIEST.., starts_on: ..today).order(:external_id)
                              .pluck(:external_id)
    return if legislatures.empty?

    calls = Party.order(:id).flat_map do |party|
      known = PartyLegislatureMember.exists?(party: party, legislature_number: ...legislatures.last)
      wanted = known ? [ legislatures.last ] : legislatures
      party.all_external_ids.product(wanted).map { |source_id, number| [ party.external_id, source_id, number ] }
    end
    calls.each_with_index { |arguments, i| set(wait: i * SPACING).perform_later(*arguments) }
  end

  def perform(external_id, source_id, legislature, page = 1)
    party = Party.find_by(external_id: external_id) or return
    body = camara.party_members(source_id, legislature: legislature, page: page)
    PartyImporter.members(party, legislature, body)
    self.class.perform_later(external_id, source_id, legislature, page + 1) if Camara::Client.next_page?(body)
  end
end
