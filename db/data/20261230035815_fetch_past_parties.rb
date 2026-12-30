# Loads the parties that have no seat in the Câmara now, then reads again the former deputies we have no party for:
# theirs may be one of those.
class FetchPastParties < DataMigration
  def up
    FetchPastPartiesJob.perform_later(1, refetch_partyless: true)
  end
end
