# Refetches every deputy's history, which now also gives their party over time (party_memberships). Queued at half the
# request budget; one that fails for good is tried again on later days.
# A no-op without deputies: the statistics chain fetches the history of new ones.
class RefetchDeputyPartyHistory < DataMigration
  SPACING = 1.second
  TRIES = 5

  def up
    Deputy.order(:id).pluck(:external_id).each_with_index do |external_id, index|
      FetchDeputyHistoryJob.set(wait: index * SPACING).perform_later(external_id, tries_left: TRIES)
    end
  end
end
