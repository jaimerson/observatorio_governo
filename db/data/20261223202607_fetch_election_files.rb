# Runs after the rollout (`rails data:migrate`), with the new code live in web and Sidekiq,
# so it may queue jobs. Do not reindex: the search index is rebuilt at the end of every deploy.
# Must be idempotent.
#
# Starts the first import of the TSE's candidates and declared assets (every election back to 2006), as a chain of
# Sidekiq jobs. The weekly FetchElectionFilesJob keeps it up to date afterwards.
class FetchElectionFiles < DataMigration
  def up
    FetchElectionFilesJob.perform_later
  end
end
