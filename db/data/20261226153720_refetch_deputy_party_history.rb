# Data migration (db/data, run after the rollout by `rake data:migrate`): refetches every deputy's history, which now
# also gives their party over time (party_memberships). Queued, a few per second; the client's throttle does the rest.
# A no-op without deputies: the statistics chain fetches the history of new ones.
class RefetchDeputyPartyHistory < DataMigration
  SPACING = 0.5.seconds

  def up
    Deputy.order(:id).pluck(:external_id).each_with_index do |external_id, index|
      FetchDeputyHistoryJob.set(wait: index * SPACING).perform_later(external_id)
    end
  end
end
