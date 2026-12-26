# Data migration (db/data, run after the rollout by `rake data:migrate`): goes over what was imported while we only
# kept the current deputies. It reads every legislature's members again (one job each), which notes everyone we don't
# have; the rest is worked through in batches by ScheduleCatchUpJob.
class FetchDeputiesMissingFromOurRecords < DataMigration
  SPACING = 2 # seconds

  def up
    # Whoever already left with their time in office still open is owed a final refresh.
    Deputy.where.not(situation: [ nil, Deputy::IN_OFFICE ])
          .where(id: OfficePeriod.where(ended_on: nil).select(:deputy_id))
          .update_all(left_at: Time.current)
    # Votings that have every vote miss nobody: only the others need reading again.
    Voting.voters_unrecorded
          .where("votes_total <= (SELECT COUNT(*) FROM votes WHERE votes.voting_id = votings.id)")
          .update_all(votes_missing: [])

    Legislature.latest_first.pluck(:external_id).each_with_index do |id, i|
      FetchLegislatureMembersJob.set(wait: (i * SPACING).seconds).perform_later(id)
    end
  end
end
