# GET /deputados?idLegislatura=N, one page per job: who sat in each legislature. Goes through the
# legislatures that are missing (the newest first), then stops; the current legislature is
# refreshed daily (its members change). Made for the deputies' years in service: their own
# history leaves out the older mandates.
class FetchLegislatureMembersJob < ApplicationJob
  include CamaraApi

  queue_as :default

  REFRESH_AFTER = 1.day

  # Legislatures whose members are missing (or, for the current one, a day old), newest first.
  def self.pending(today: Date.current)
    current = Legislature.current(today)
    stale_current = Legislature.where(id: current&.id).where("members_fetched_at < ?", REFRESH_AFTER.ago)
    Legislature.where(members_fetched_at: nil).or(stale_current).latest_first
  end

  def perform(legislature_external_id = nil, page = 1)
    legislature = if legislature_external_id
      Legislature.find_by!(external_id: legislature_external_id)
    else
      self.class.pending.first
    end
    return unless legislature

    body = camara.deputies(page: page, legislature: legislature.external_id)
    MembershipImporter.page(legislature, body)

    if Camara::Client.next_page?(body)
      self.class.perform_later(legislature.external_id, page + 1)
    else
      MembershipImporter.finish(legislature)
      self.class.perform_later if self.class.pending.exists? # the next legislature
    end
  end
end
