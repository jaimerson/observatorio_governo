# Data migration: fills the new party columns now instead of at the next daily chain.
class RefetchPartyDetails < DataMigration
  def up
    Party.seated.order(:id).pluck(:external_id).each { |external_id| FetchPartyDetailJob.perform_later(external_id) }
  end
end
