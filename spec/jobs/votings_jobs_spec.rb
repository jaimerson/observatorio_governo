require "rails_helper"

RSpec.describe "Votings fetch jobs" do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:client) { instance_double(Camara::Client) }
  let(:last_page) { [ { "rel" => "self" } ] }
  let(:next_page) { [ { "rel" => "next" } ] }
  let!(:deputy) { create(:deputy) }

  before { allow(Camara::Client).to receive(:new).and_return(client) }

  def item(id, date: "2026-03-10")
    { "id" => id, "data" => date, "dataHoraRegistro" => "#{date}T15:00:00", "siglaOrgao" => "PLEN",
      "descricao" => "Aprovado.", "aprovacao" => 1 }
  end

  describe FetchVotingsJob do
    it "stores a page and queues the next while there is one" do
      allow(client).to receive(:votings).and_return("dados" => [ item("1-1") ], "links" => next_page)

      expect { described_class.perform_now(2026, 3) }.to have_enqueued_job(described_class).with(2026, 3, 2)
      expect(Voting.pluck(:external_id)).to eq([ "1-1" ])
      expect(VotingMonth.find_by(year: 2026, month: 3).listed_at).to be_nil
    end

    it "lists a month again without duplicating its votings, and queues the votes still missing" do
      allow(client).to receive(:votings).and_return("dados" => [ item("1-1"), item("1-2") ], "links" => last_page)
      described_class.perform_now(2026, 3)
      Voting.find_by!(external_id: "1-1").update!(votes_fetched_at: Time.current)

      expect { described_class.perform_now(2026, 3) }.to have_enqueued_job(FetchVotingVotesJob).with("1-2").once
      expect(Voting.count).to eq(2)
      expect(VotingMonth.find_by(year: 2026, month: 3).listed_at).to be_present
    end

    it "marks the month failed when the API gives up" do
      described_class.new(2020, 1).give_up

      expect(VotingMonth.find_by(year: 2020, month: 1).failed_at).to be_present
    end
  end

  describe FetchVotingVotesJob do
    let!(:voting) { create(:voting, external_id: "1-1", voted_on: Date.new(2020, 5, 5)) }
    let(:votes) do
      { "dados" => [ { "tipoVoto" => "Sim", "dataRegistroVoto" => "2020-05-05T15:00:00",
                       "deputado_" => { "id" => deputy.external_id } },
                     { "tipoVoto" => "Não", "deputado_" => { "id" => 999_999_999 } } ] }
    end

    it "keeps the votes of our deputies, and asks for the bills voted on" do
      allow(client).to receive(:voting_votes).with("1-1").and_return(votes)

      expect { described_class.perform_now("1-1") }.to have_enqueued_job(FetchVotingDetailJob).with("1-1")

      expect(Vote.pluck(:deputy_id, :choice)).to eq([ [ deputy.id, "Sim" ] ])
      expect(voting.reload.votes_fetched_at).to be_present
    end

    it "is idempotent" do
      allow(client).to receive(:voting_votes).and_return(votes)

      2.times { described_class.perform_now("1-1") }

      expect(Vote.count).to eq(1)
    end

    it "does not ask for bills when nobody voted by name" do
      allow(client).to receive(:voting_votes).and_return("dados" => [])

      expect { described_class.perform_now("1-1") }.not_to have_enqueued_job(FetchVotingDetailJob)
      expect(voting.reload.votes_fetched_at).to be_present
    end

    it "completes an old month once every voting has its votes" do
      allow(client).to receive(:voting_votes).and_return("dados" => [])
      VotingMonth.for(2020, 5).update!(listed_at: Time.current)

      described_class.perform_now("1-1")

      expect(VotingMonth.find_by(year: 2020, month: 5).completed_at).to be_present
    end
  end

  describe FetchVotingDetailJob do
    let!(:voting) { create(:voting, external_id: "1-1") }
    let(:body) do
      { "dados" => { "proposicoesAfetadas" => [
        { "id" => 77, "siglaTipo" => "PL", "numero" => 5, "ano" => 2024, "ementa" => "Altera a lei.",
          "dataApresentacao" => "2024-01-01T10:00" } ] } }
    end

    it "links the voting to the bill without ever storing a bill twice" do
      authored = Proposition.create!(external_id: 77, type_code: "PL", summary: "Altera a lei.", status_code: 1140)
      other = create(:voting, external_id: "1-2")
      allow(client).to receive(:voting).and_return(body)

      described_class.perform_now("1-1")
      described_class.perform_now("1-1")
      described_class.perform_now("1-2")

      expect(Proposition.where(external_id: 77).count).to eq(1)
      expect(authored.reload.status_code).to eq(1140)
      expect(voting.propositions).to eq([ authored ])
      expect(other.propositions).to eq([ authored ])
      expect(VotingProposition.count).to eq(2)
    end

    it "adds a bill we did not have" do
      allow(client).to receive(:voting).and_return(body)

      described_class.perform_now("1-1")

      expect(Proposition.find_by!(external_id: 77)).to have_attributes(type_code: "PL", number: 5, year: 2024)
    end
  end

  describe "completeness" do
    let!(:voting) { create(:voting, external_id: "1-1", voted_on: Date.new(2020, 5, 5)) }

    it "rechecks the votes of a voting once, a day after it, in case they were still coming in" do
      voting.update!(registered_at: 3.days.ago, voted_on: 3.days.ago.to_date, votes_fetched_at: 3.days.ago + 1.hour)
      expect(Voting.votes_pending).to include(voting)

      voting.update!(votes_fetched_at: 1.day.ago)
      expect(Voting.votes_pending).not_to include(voting)

      voting.update!(registered_at: 2.hours.ago, voted_on: Date.current, votes_fetched_at: 1.hour.ago)
      expect(Voting.votes_pending).not_to include(voting) # too soon to say it is final: waits for the day to pass
    end

    it "records how many votes the API lists, and stores only our deputies'" do
      allow(client).to receive(:voting_votes).and_return(
        "dados" => [ { "tipoVoto" => "Sim", "deputado_" => { "id" => deputy.external_id } },
                     { "tipoVoto" => "Não", "deputado_" => { "id" => 999_999_999 } } ]
      )

      FetchVotingVotesJob.perform_now("1-1")

      expect(voting.reload.votes_total).to eq(2)
      expect(Vote.count).to eq(1)
    end

    it "queues the bills of roll calls that lack them when the month is listed again, until they are in" do
      Vote.create!(voting: voting, deputy: deputy, choice: "Sim")
      voting.update!(votes_fetched_at: 3.days.ago)
      allow(client).to receive(:votings).and_return("dados" => [ item("1-1", date: "2020-05-05") ], "links" => last_page)

      expect { FetchVotingsJob.perform_now(2020, 5) }.to have_enqueued_job(FetchVotingDetailJob).with("1-1")
      expect(VotingMonth.find_by(year: 2020, month: 5)).not_to be_complete
    end

    it "keeps a failed detail aside for a while, then tries it again" do
      Vote.create!(voting: voting, deputy: deputy, choice: "Sim")
      voting.update!(votes_fetched_at: 3.days.ago)
      FetchVotingDetailJob.new("1-1").give_up
      allow(client).to receive(:votings).and_return("dados" => [ item("1-1", date: "2020-05-05") ], "links" => last_page)

      expect { FetchVotingsJob.perform_now(2020, 5) }.not_to have_enqueued_job(FetchVotingDetailJob)

      voting.update!(detail_failed_at: 7.hours.ago)
      expect { FetchVotingsJob.perform_now(2020, 5) }.to have_enqueued_job(FetchVotingDetailJob)
    end

    it "fetches the status of a project that only a vote brought in" do
      allow(client).to receive(:voting).and_return(
        "dados" => { "proposicoesAfetadas" => [ { "id" => 77, "siglaTipo" => "PL", "numero" => 5, "ano" => 2024 },
                                                { "id" => 78, "siglaTipo" => "REQ", "numero" => 1, "ano" => 2024 } ] }
      )

      expect { FetchVotingDetailJob.perform_now("1-1") }.to have_enqueued_job(FetchPropositionStatusJob).with(77).once
    end
  end

  describe ScheduleVotingsBackfillJob do
    it "queues the newest months that are not done, skipping those in work, up to the limit" do
      travel_to Date.new(2026, 5, 15) do
        create(:legislature, external_id: 57, starts_on: Date.new(2026, 2, 1), ends_on: Date.new(2030, 1, 31))
        LegislatureMembership.create!(deputy: deputy, legislature: Legislature.first)
        VotingMonth.for(2026, 4).update!(completed_at: Time.current)
        VotingMonth.for(2026, 3).update!(requested_at: 1.minute.ago)

        expect { described_class.perform_now }.to have_enqueued_job(FetchVotingsJob).with(2026, 2).once
        expect(VotingMonth.find_by(year: 2026, month: 2).requested_at).to be_present
      end
    end
  end

  it "FetchRecentVotingsJob starts this month and last" do
    travel_to Date.new(2026, 5, 15) do
      expect { FetchRecentVotingsJob.perform_now }
        .to have_enqueued_job(FetchVotingsJob).with(2026, 5).and have_enqueued_job(FetchVotingsJob).with(2026, 4)
    end
  end
end
