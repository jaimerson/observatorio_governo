# Backfills bills' time of presentation, some batches per run until none is left. Also catches bills that arrive
# without one later (those named by a voting's detail). Makes no API call itself.
class SchedulePropositionTimesJob < ApplicationJob
  queue_as :default

  BATCHES = 20
  SPACING = 5.seconds

  def perform
    claim.each_slice(Proposition::IDS_PER_REQUEST).with_index do |ids, i|
      FetchPropositionTimesJob.set(wait: i * SPACING).perform_later(ids)
    end
  end

  private

  # Marks the next batches as asked for and returns their ids, newest first, in one statement.
  def claim
    due = Proposition.time_due.order(id: :desc).limit(BATCHES * Proposition::IDS_PER_REQUEST).select(:id)
    ActiveRecord::Base.connection.exec_query(
      "UPDATE propositions SET presented_at_requested_at = now() AT TIME ZONE 'UTC' " \
      "WHERE id IN (#{due.to_sql}) RETURNING id, external_id"
    ).rows.sort.reverse.map(&:last)
  end
end
