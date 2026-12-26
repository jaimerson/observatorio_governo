require "rails_helper"

RSpec.describe "Fetching the deputies we don't have" do
  include ActiveJob::TestHelper

  let(:client) { instance_double(Camara::Client) }
  let!(:party) { create(:party, identifier: "PT") }
  let!(:state) { create(:state, abbreviation: "SP") }
  let!(:legislature) { create(:legislature, external_id: 56, starts_on: Date.new(2019, 2, 1), ends_on: Date.new(2023, 1, 31)) }
  let!(:voting) { create(:voting, external_id: "1-1", voted_on: Date.new(2020, 5, 5)) }

  before { allow(Camara::Client).to receive(:new).and_return(client) }

  def votes(*ids)
    { "dados" => ids.map { |id| { "tipoVoto" => "Sim", "deputado_" => { "id" => id } } } }
  end

  def detail(id, party_identifier: "PT")
    { "dados" => { "id" => id, "nomeCivil" => "PESSOA TESTE",
                   "ultimoStatus" => { "nome" => "Pessoa Teste", "situacao" => "Fim de Mandato", "siglaUf" => "SP",
                                       "siglaPartido" => party_identifier, "idLegislatura" => 56 } } }
  end

  it "asks for each missing voter once, however many votings list them" do
    other = create(:voting, external_id: "2-1")

    VotingImporter.votes(voting, votes(7, 8))
    VotingImporter.votes(other, votes(7))

    expect(enqueued_jobs.select { |job| job["job_class"] == "FetchUnknownDeputyJob" }.map { |job| job["arguments"] })
      .to eq([ [ 7 ], [ 8 ] ])
    expect(voting.reload.votes_missing).to eq([ 7, 8 ])
  end

  it "asks again when a fetch was lost, but not soon after it failed" do
    UnknownDeputy.note([ 7, 8 ])
    UnknownDeputy.where(external_id: 7).update_all(requested_at: 2.days.ago)
    UnknownDeputy.where(external_id: 8).update_all(requested_at: 2.days.ago, failed_at: 2.days.ago)
    clear_enqueued_jobs

    UnknownDeputy.note([ 7, 8 ])

    expect(enqueued_jobs.map { |job| job["arguments"] }).to eq([ [ 7 ] ])
  end

  it "creates the deputy with party, state and legislature, then reads their history" do
    allow(client).to receive(:deputy).with(7).and_return(detail(7))
    UnknownDeputy.note([ 7 ])

    expect { FetchUnknownDeputyJob.perform_now(7) }.to have_enqueued_job(FetchDeputyHistoryJob).with(7)

    expect(Deputy.find_by!(external_id: 7)).to have_attributes(name: "Pessoa Teste", party: party, state: state,
                                                              legislature: legislature, former?: true)
    expect(UnknownDeputy.find_by!(external_id: 7).resolved_at).to be_present
  end

  it "shows no party rather than a wrong one when theirs is not among ours" do
    allow(client).to receive(:deputy).and_return(detail(7, party_identifier: "XYZ"))

    FetchUnknownDeputyJob.perform_now(7)

    expect(Deputy.find_by!(external_id: 7).party).to be_nil
  end

  it "links the legislatures and bills that mentioned them" do
    bill = create(:proposition)
    UnknownDeputy.note([ 7 ], legislature_id: legislature.id, fetch: false)
    UnknownDeputy.note([ 7 ], proposition_id: bill.id)
    allow(client).to receive(:deputy).and_return(detail(7))

    FetchUnknownDeputyJob.perform_now(7)

    deputy = Deputy.find_by!(external_id: 7)
    expect(deputy.legislature_memberships.map(&:legislature)).to eq([ legislature ])
    expect(deputy.propositions).to eq([ bill ])
  end

  it "remembers a failure" do
    UnknownDeputy.note([ 7 ])
    FetchUnknownDeputyJob.new(7).give_up

    expect(UnknownDeputy.find_by!(external_id: 7).failed_at).to be_present
  end

  it "refetches a voting once its missing voters are in, and then no more" do
    current = create(:deputy, external_id: 1)
    VotingImporter.votes(voting, votes(current.external_id, 7, 8))
    allow(client).to receive(:deputy) { |id| detail(id) }

    FetchUnknownDeputyJob.perform_now(7)
    expect(Voting.ready_to_refetch).to be_empty # 8 is still on the way
    FetchUnknownDeputyJob.perform_now(8)

    expect { RefetchVotesJob.perform_now }.to have_enqueued_job(FetchVotingVotesJob).with("1-1")
    VotingImporter.votes(voting, votes(current.external_id, 7, 8))
    expect(voting.votes.count).to eq(3)
    expect(Voting.ready_to_refetch).to be_empty
    expect(VotingResults.new(voting.reload)).to be_complete
  end

  it "goes ahead without a voter whose fetch failed, and does not loop over them" do
    VotingImporter.votes(voting, votes(7, 8))
    allow(client).to receive(:deputy) { |id| detail(id) }
    FetchUnknownDeputyJob.perform_now(7)
    FetchUnknownDeputyJob.new(8).give_up

    expect(Voting.ready_to_refetch).to contain_exactly(voting)
    VotingImporter.votes(voting, votes(7, 8))
    expect(Voting.ready_to_refetch).to be_empty
  end

  it "links a bill's deputy authors and asks for the ones we don't have" do
    bill = create(:proposition)
    known = create(:deputy, external_id: 1)
    base = "https://dadosabertos.camara.leg.br/api/v2"
    allow(client).to receive(:proposition_authors).with(bill.external_id).and_return(
      "dados" => [ { "uri" => "#{base}/deputados/1" }, { "uri" => "#{base}/deputados/7" }, { "uri" => "#{base}/orgaos/4" } ]
    )

    expect { FetchPropositionAuthorsJob.perform_now(bill.external_id) }
      .to have_enqueued_job(FetchUnknownDeputyJob).with(7).once

    expect(bill.deputies).to eq([ known ])
    expect(bill.reload.authors_fetched_at).to be_present
    expect(UnknownDeputy.find_by!(external_id: 7).proposition_ids).to eq([ bill.id ])
  end

  it "notes, without yet fetching them, the members of a legislature we don't have" do
    expect { MembershipImporter.page(legislature, "dados" => [ { "id" => 7 } ]) }.not_to have_enqueued_job

    expect(UnknownDeputy.find_by!(external_id: 7).legislature_ids).to eq([ legislature.id ])
  end

  it "keeps the voting history from reaching back for people who left" do
    create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31))
      .memberships.create!(deputy: create(:deputy))
    legislature.memberships.create!(deputy: create(:deputy, :former))

    expect(VotingPlan.floor).to eq(Date.new(2023, 2, 1))
  end

  it "runs the data migration by queueing only" do
    require Rails.root.glob("db/data/*_fetch_deputies_missing_from_our_records.rb").first.to_s
    voting.update!(votes_total: 2)
    gone = create(:office_period, deputy: create(:deputy, :former)).deputy

    expect { FetchDeputiesMissingFromOurRecords.new.up }
      .to have_enqueued_job(FetchVotingVotesJob).with("1-1")
      .and have_enqueued_job(FetchLegislatureMembersJob).with(56)
    expect(Deputy.where.not(left_at: nil)).to eq([ gone ])
  end
end
