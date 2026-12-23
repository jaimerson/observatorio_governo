# Decides which of the TSE's election files need importing (see FetchElectionFilesJob): a file never imported, or a
# general election's file the TSE has updated since. Marks them `pending`; ImportElectionFileJob works through them.
#
# Only elections that have an assets file are imported (2006 on): the older ones list candidates and nothing else,
# and candidates without assets are of no use to us.
module ElectionFilePlan
  # Returns the number of files now pending. `force` marks every file, to import everything again.
  def self.refresh(client: Tse::Client.new, force: false)
    remotes = client.files
    years = remotes.select { |remote| remote.kind == :assets }.to_set(&:year)
    remotes = remotes.select { |remote| years.include?(remote.year) }
    ElectionFile.pending.where.not(election_year: years).update_all(pending: false)

    remotes.each do |remote|
      file = ElectionFile.find_or_initialize_by(election_year: remote.year, kind: remote.kind)
      file.url = remote.url
      # The date of an already imported file is only asked about when it can change what we do.
      modified = client.modified_at(remote.url) if file.imported_at && file.general? && !force
      file.pending = force || file.stale?(modified)
      file.save!
    end
    ElectionFile.pending.count
  end
end
