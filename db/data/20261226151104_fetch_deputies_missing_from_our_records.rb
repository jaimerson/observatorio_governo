# Data migration (db/data, run after the rollout by `rake data:migrate`): goes once over what was imported while we
# only kept the current deputies, so the voters, authors and members we skipped are noticed (and then fetched).
# Also owes a final refresh to whoever already left with their time in office still open; the rest it queues.
class FetchDeputiesMissingFromOurRecords < DataMigration
  SPACING = 0.2 # seconds, under the throttle's rate

  def up
    Deputy.where.not(situation: [ nil, Deputy::IN_OFFICE ])
          .where(id: OfficePeriod.where(ended_on: nil).select(:deputy_id))
          .update_all(left_at: Time.current)

    jobs = Voting.incomplete.pluck(:external_id).map { |id| [ FetchVotingVotesJob, id ] }
    jobs += Proposition.voted.where(authors_fetched_at: nil).pluck(:external_id)
                       .map { |id| [ FetchPropositionAuthorsJob, id ] }
    jobs += Legislature.latest_first.pluck(:external_id).map { |id| [ FetchLegislatureMembersJob, id ] }
    jobs.each_with_index { |(job, id), i| job.set(wait: (i * SPACING).seconds).perform_later(id) }
  end
end
