require "rails_helper"

RSpec.describe "election files jobs" do
  let(:cdn) { "https://cdn.tse.jus.br/estatistica/sead/odsele" }
  let(:client) { instance_double(Tse::Client) }
  let(:dir) { Dir.mktmpdir }

  after { FileUtils.rm_rf(dir) }

  def remote(year, kind)
    prefix = kind == :assets ? "bem_candidato" : "consulta_cand"
    Tse::Client::RemoteFile.new(year: year, kind: kind, url: "#{cdn}/#{prefix}/#{prefix}_#{year}.zip")
  end

  describe ElectionFilePlan do
    let(:remotes) { [ remote(2020, :candidacies), remote(2020, :assets), remote(2022, :candidacies), remote(2022, :assets) ] }
    before { allow(client).to receive_messages(files: remotes, modified_at: Time.utc(2026, 12, 20)) }

    it "marks files never imported as pending, and remembers where they are" do
      expect(described_class.refresh(client: client)).to eq(4)

      expect(ElectionFile.pluck(:election_year, :kind, :pending)).to contain_exactly(
        [ 2020, "candidacies", true ], [ 2020, "assets", true ], [ 2022, "candidacies", true ], [ 2022, "assets", true ]
      )
      expect(ElectionFile.find_by(election_year: 2022, kind: :assets).url).to end_with("bem_candidato_2022.zip")
    end

    it "re-checks an imported general election by date and never a municipal one" do
      imported = Time.utc(2026, 12, 10)
      create(:election_file, election_year: 2020, imported_at: imported, remote_modified_at: imported)
      create(:election_file, election_year: 2022, imported_at: imported, remote_modified_at: imported)
      create(:election_file, election_year: 2022, kind: :assets, imported_at: imported, remote_modified_at: Time.utc(2026, 12, 20))

      create(:election_file, election_year: 2020, kind: :assets, imported_at: imported, remote_modified_at: imported)

      expect(described_class.refresh(client: client)).to eq(1)

      expect(ElectionFile.pending.pluck(:election_year, :kind)).to eq([ [ 2022, "candidacies" ] ])
      expect(client).not_to have_received(:modified_at).with(a_string_matching(/2020/))
    end

    it "reads the municipal files again only when a deputy was created after they were imported" do
      imported = Time.utc(2026, 12, 10)
      create(:election_file, election_year: 2020, imported_at: imported, remote_modified_at: imported)
      create(:election_file, election_year: 2020, kind: :assets, imported_at: imported, remote_modified_at: imported)
      create(:deputy, created_at: imported - 1.day)

      expect { described_class.refresh(client: client) }.not_to(change { ElectionFile.where(pending: true, election_year: 2020).count })

      create(:deputy, created_at: imported + 1.day)
      described_class.refresh(client: client)

      expect(ElectionFile.where(election_year: 2020).pluck(:pending)).to all(be(true))
    end

    it "leaves out elections without an assets file (the portal's oldest years list candidates only)" do
      stale = create(:election_file, election_year: 1998, pending: true, url: "#{cdn}/consulta_cand/consulta_cand_1998.zip")
      allow(client).to receive(:files).and_return(remotes + [ remote(1998, :candidacies), remote(2004, :candidacies) ])

      expect(described_class.refresh(client: client)).to eq(4)

      expect(ElectionFile.pluck(:election_year)).to contain_exactly(1998, 2020, 2020, 2022, 2022)
      expect(stale.reload.pending).to be(false)
    end

    it "refuses a listing with no assets file instead of marking the work as done" do
      pending_file = create(:election_file, election_year: 2022, pending: true)
      allow(client).to receive(:files).and_return([ remote(2022, :candidacies) ])

      expect { described_class.refresh(client: client) }.to raise_error(Tse::Error, /no assets file/)
      expect(pending_file.reload.pending).to be(true)
    end

    it "marks everything with force" do
      create(:election_file, election_year: 2020, imported_at: Time.current)

      expect(described_class.refresh(client: client, force: true)).to eq(4)
    end
  end

  describe FetchElectionFilesJob do
    it "starts the import chain only when something is pending" do
      allow(ElectionFilePlan).to receive(:refresh).and_return(0, 2)

      expect { described_class.perform_now }.not_to have_enqueued_job(ImportElectionFileJob)
      expect { described_class.perform_now }.to have_enqueued_job(ImportElectionFileJob)
    end

    it "is scheduled weekly" do
      entry = Rails.application.config.x.sidekiq_schedule.fetch("fetch_election_files")

      expect(entry).to include("class" => "FetchElectionFilesJob", "cron" => "30 4 * * 0 America/Sao_Paulo")
    end
  end

  describe ImportElectionFileJob do
    let(:candidates_zip) do
      tse_zip(dir, "consulta_cand_2022", TseZip::CANDIDACY_HEADERS, [ candidacy_row ])
    end
    let(:assets_zip) { tse_zip(dir, "bem_candidato_2022", TseZip::ASSET_HEADERS, [ asset_row, asset_row("NR_ORDEM_BEM_CANDIDATO" => 2) ]) }

    before do
      allow(Tse::Client).to receive(:new).and_return(client)
      allow(client).to receive(:download) { |url, path| FileUtils.cp(url.include?("bem_") ? assets_zip : candidates_zip, path); Time.utc(2026, 12, 23) }
    end

    it "imports a file after another, candidates first, and queues itself while files wait" do
      candidates = create(:election_file, election_year: 2022, kind: :candidacies, pending: true)
      assets = create(:election_file, election_year: 2022, kind: :assets, pending: true,
                                      url: "#{cdn}/bem_candidato/bem_candidato_2022.zip")

      expect { described_class.perform_now }.to have_enqueued_job(described_class)
      expect(candidates.reload).to have_attributes(pending: false, rows_count: 1, remote_modified_at: Time.utc(2026, 12, 23), started_at: nil)
      expect(Candidacy.count).to eq(1)

      described_class.perform_now

      expect(assets.reload).to have_attributes(pending: false, rows_count: 2)
      expect(Candidacy.first).to have_attributes(assets_total_cents: 4_000_000, assets_count: 2)
    end

    it "does nothing when no file is pending" do
      expect { described_class.perform_now }.not_to have_enqueued_job(described_class)
      expect(client).not_to have_received(:download)
    end

    it "will not import assets before their election's candidates" do
      file = create(:election_file, election_year: 2022, kind: :assets, pending: true)

      expect { described_class.perform_now }.to have_enqueued_job(described_class) # a retry, later

      expect(client).not_to have_received(:download)
      expect(file.reload).to have_attributes(pending: true, started_at: nil)
    end

    it "frees the file when the download fails, so the retry can take it" do
      file = create(:election_file, pending: true)
      allow(client).to receive(:download).and_raise(Tse::Error, "boom")

      expect { described_class.perform_now }.to have_enqueued_job(described_class).on_queue("default")
      expect(file.reload).to have_attributes(pending: true, started_at: nil, imported_at: nil)
    end

    it "gives up on a file that keeps failing: reports it, marks it failed and moves on" do
      file = create(:election_file, pending: true)
      allow(client).to receive(:download).and_raise(Tse::Error, "boom")
      expect(IssueReporter).to receive(:error).with(/2022 candidacies \(Tse::Error\)/, fingerprint: "tse-import-gave-up")
      job = described_class.new
      expect { job.perform }.to raise_error(Tse::Error) # a failed attempt: the file is claimed, then freed

      expect { job.give_up(Tse::Error.new("boom")) }.to have_enqueued_job(described_class)

      expect(file.reload).to have_attributes(pending: false, started_at: nil)
      expect(file.failed_at).to be_present
    end

    it "retries and gives up on any failure, not only the TSE's: one broken file must not hold back the rest" do
      create(:election_file, pending: true)
      allow(client).to receive(:download).and_raise(ArgumentError, "invalid value for BigDecimal()")

      expect { described_class.perform_now }.to have_enqueued_job(described_class)
      expect(described_class.rescue_handlers.map(&:first)).to include("StandardError")
    end
  end
end
