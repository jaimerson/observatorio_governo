# Imports the next pending TSE file (see ElectionFile.claim_next) and then queues itself for the one after, until none
# is left. One file at a time keeps the load on the TSE and on our own database small. A file that keeps failing is
# reported, marked failed (the weekly job tries it again) and the chain moves on.
class ImportElectionFileJob < ApplicationJob
  queue_as :default

  # Not only Tse::Error: whatever goes wrong with a file (a CSV or database error, a value nobody foresaw) must end in
  # give_up, or the same file is claimed first again and every file after it waits.
  retry_on StandardError, wait: :polynomially_longer, attempts: 5
  after_discard { |job, error| job.give_up(error) }

  def perform
    @file = ElectionFile.claim_next
    return unless @file

    imported = false
    begin
      ElectionFileImporter.import(@file)
      imported = true
    ensure
      # Let the retry (or a restarted Sidekiq) take the file again, however this ended.
      @file.update_columns(started_at: nil) unless imported
    end
    self.class.perform_later
  end

  def give_up(error)
    return unless @file

    @file.update!(pending: false, failed_at: Time.current, started_at: nil)
    IssueReporter.error("TSE election file import gave up: #{@file.election_year} #{@file.kind} (#{error.class})",
                        fingerprint: "tse-import-gave-up")
    self.class.perform_later
  end
end
