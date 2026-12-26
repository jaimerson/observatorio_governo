# Data migration: fills the feed with the last year of what we already hold.
class BuildFeed < DataMigration
  def up
    RefreshFeedJob.perform_later(full: true)
  end
end
