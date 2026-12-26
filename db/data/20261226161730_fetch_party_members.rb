# Data migration: queues the bench history of every party (FetchPartyMembersJob).
class FetchPartyMembers < DataMigration
  def up
    FetchPartyMembersJob.enqueue_all
  end
end
