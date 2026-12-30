# Loads the parties that have no seat in the Câmara now, then reads again the former deputies we have no party for:
# theirs may be one of those. Idempotent: a deputy who gets a party is not asked for again.
class FetchPastParties < DataMigration
  WAIT = 5.minutes # for the parties to arrive
  SPACING = 0.5 # seconds

  def up
    FetchPastPartiesJob.perform_later

    ids = Deputy.not_active.where(party_id: nil).where.not(details_fetched_at: nil).order(:id).pluck(:external_id)
    ids.each_with_index { |id, i| FetchDeputyDetailJob.set(wait: WAIT + (i * SPACING)).perform_later(id) }
    say "queued #{ids.size} former deputies without a party"
  end
end
