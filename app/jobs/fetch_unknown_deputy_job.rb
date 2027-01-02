# GET /deputados/{id} for someone we have no row for (see UnknownDeputy): creates the deputy, links what was waiting
# for them and reads their history. Their votes arrive with the refetch of the votings (RefetchVotesJob).
class FetchUnknownDeputyJob < ApplicationJob
  include CamaraApi

  queue_as :default

  retry_on ActiveRecord::RecordNotUnique # someone else created the row in the meantime
  after_discard { |job, _error| job.give_up }

  def perform(external_id)
    deputy = Deputy.find_by(external_id: external_id) || DeputyImporter.detail(camara.deputy(external_id))
    UnknownDeputy.resolve(deputy)
    CheckDeputyPhotoJob.enqueue_for(deputy)
    FetchDeputyHistoryJob.perform_later(external_id) if deputy.history_fetched_at.nil?
  end

  def give_up
    UnknownDeputy.where(external_id: arguments.first)
                 .update_all([ "failed_at = ?, failures = failures + 1", Time.current ])
    IssueReporter.warn("unknown deputy gave up #{arguments.first}", fingerprint: "unknown-deputy-gave-up")
  end
end
