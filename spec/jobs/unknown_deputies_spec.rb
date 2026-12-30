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

  def queued(job) = enqueued_jobs.select { |j| j["job_class"] == job }.map { |j| j["arguments"].first }

  it "notes each missing voter once, however many votings list them, and queues nothing yet" do
    other = create(:voting, external_id: "2-1")

    expect do
      VotingImporter.votes(voting, votes(7, 8))
      VotingImporter.votes(other, votes(7))
    end.not_to have_enqueued_job

    expect(UnknownDeputy.pluck(:external_id)).to contain_exactly(7, 8)
    expect(voting.reload.votes_missing).to eq([ 7, 8 ])
  end

  it "fetches them a batch per run, each one once" do
    UnknownDeputy.note((1..60).to_a)

    ScheduleCatchUpJob.perform_now
    expect(queued("FetchUnknownDeputyJob")).to eq(60.downto(11).to_a)
    clear_enqueued_jobs
    ScheduleCatchUpJob.perform_now
    expect(queued("FetchUnknownDeputyJob")).to eq(10.downto(1).to_a)
  end

  it "asks again when a fetch was lost or long ago failed, and not for ever" do
    UnknownDeputy.note([ 7, 8, 9 ])
    UnknownDeputy.update_all(requested_at: 2.days.ago)
    UnknownDeputy.where(external_id: 8).update_all(failed_at: 2.days.ago, failures: 1)
    UnknownDeputy.where(external_id: 9).update_all(failed_at: 8.days.ago, failures: UnknownDeputy::MAX_FAILURES)

    expect(UnknownDeputy.claim(10)).to eq([ 7 ])
  end

  it "reads again, in batches, what was imported before we noted who was missing" do
    old = create(:voting, external_id: "3-1", votes_fetched_at: Time.current, votes_total: 2)
    bill = create(:proposition)
    VotingProposition.create!(voting: old, proposition: bill)

    ScheduleCatchUpJob.perform_now
    expect(queued("FetchVotingVotesJob")).to eq([ "3-1" ])
    expect(queued("FetchPropositionAuthorsJob")).to eq([ bill.external_id ])

    clear_enqueued_jobs
    VotingImporter.votes(old, votes(7, 8))
    ScheduleCatchUpJob.perform_now
    expect(queued("FetchVotingVotesJob")).to be_empty
    expect(queued("FetchPropositionAuthorsJob")).to be_empty # asked for today already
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
    UnknownDeputy.note([ 7 ], legislature_id: legislature.id)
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

    FetchPropositionAuthorsJob.perform_now(bill.external_id)

    expect(bill.deputies).to eq([ known ])
    expect(bill.reload.authors_fetched_at).to be_present
    expect(UnknownDeputy.find_by!(external_id: 7).proposition_ids).to eq([ bill.id ])
  end

  it "notes the members of a legislature we don't have" do
    MembershipImporter.page(legislature, "dados" => [ { "id" => 7 } ])

    expect(UnknownDeputy.find_by!(external_id: 7).legislature_ids).to eq([ legislature.id ])
  end

  it "keeps the voting history from reaching back for people who left" do
    create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31))
      .memberships.create!(deputy: create(:deputy))
    legislature.memberships.create!(deputy: create(:deputy, :former))

    expect(VotingPlan.floor).to eq(Date.new(2023, 2, 1))
  end

  it "runs the data migration queueing only the member lists" do
    require Rails.root.glob("db/data/*_fetch_deputies_missing_from_our_records.rb").first.to_s
    voting.update!(votes_total: 2, votes_fetched_at: Time.current)
    complete = create(:voting, external_id: "4-1", votes_total: 0, votes_fetched_at: Time.current)
    gone = create(:office_period, deputy: create(:deputy, :former)).deputy

    expect { FetchDeputiesMissingFromOurRecords.new.up }
      .to have_enqueued_job(FetchLegislatureMembersJob).with(56)

    expect(enqueued_jobs.size).to eq(Legislature.count)
    expect(Voting.voters_unrecorded).to contain_exactly(voting)
    expect(complete.reload.votes_missing).to eq([])
    expect(Deputy.where.not(left_at: nil)).to eq([ gone ])
  end
end
