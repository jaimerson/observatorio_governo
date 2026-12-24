# Downloads one of the TSE's files and imports it (CandidacyImporter or AssetImporter), then records where we are.
# Idempotent: importing a file again leaves the same rows.
class ElectionFileImporter
  def self.import(file, client: Tse::Client.new)
    candidates = ElectionFile.candidacies.where(election_year: file.election_year)
    if file.assets? && !candidates.where.not(imported_at: nil).exists?
      raise Tse::Error, "the candidates of #{file.election_year} are not imported yet"
    end

    Dir.mktmpdir("tse") do |dir|
      zip = File.join(dir, "file.zip")
      modified = client.download(file.url, zip)
      rows = (file.assets? ? AssetImporter : CandidacyImporter).file(file.election_year, zip)
      file.update!(imported_at: Time.current, remote_modified_at: modified, rows_count: rows, pending: false,
                   started_at: nil, failed_at: nil)
    end
    file
  end
end
