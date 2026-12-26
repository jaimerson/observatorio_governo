require "rails_helper"

RSpec.describe "AI summary jobs" do
  include ActiveJob::TestHelper

  let(:summary) do
    Claude::Client::Summary.new(texts: { "pt-BR" => "Resumo.", "en" => "Summary." }, input_tokens: 900,
                                output_tokens: 100)
  end
  let(:client) { instance_double(Claude::Client, summarize: summary) }
  let(:deputy) do
    create(:deputy, name: "Deputada Teste", cpf: "00000000000", birth_city: "Cidade", office_email: "x@example.com")
  end

  before do
    stub_const("AiSummaryRun::KEY", "test:ai_summaries:run:#{SecureRandom.hex(4)}")
    allow(Claude::Client).to receive_messages(configured?: true, new: client)
    deputy.proposition_authorships.create!(proposition: create(:proposition, summary: "Institui um programa."))
  end

  after { AiSummaryRun.redis.del(AiSummaryRun::KEY) }

  it "writes the summary from public records only, then queues the next deputy" do
    following = create(:deputy)

    GenerateAiSummaryJob.perform_now(deputy.id)

    expect(deputy.reload.ai_summary).to eq("pt-BR" => "Resumo.", "en" => "Summary.")
    expect(deputy.ai_summary_generated_at).to be_present
    expect(deputy).to have_attributes(ai_summary_input_tokens: 900, ai_summary_output_tokens: 100)
    expect(client).to have_received(:summarize) do |records|
      expect(records["recent_authored_bills"].first).to include("summary" => "Institui um programa.")
      expect(records.to_json).not_to include("00000000000", "Cidade", "x@example.com")
    end
    expect(GenerateAiSummaryJob).to have_been_enqueued.with(following.id, nil)
  end

  it "makes no call when nothing changed, and calls again when something did" do
    2.times { GenerateAiSummaryJob.perform_now(deputy.id) }
    expect(client).to have_received(:summarize).once

    deputy.proposition_authorships.create!(proposition: create(:proposition, summary: "Altera uma lei."))
    GenerateAiSummaryJob.perform_now(deputy.id)
    expect(client).to have_received(:summarize).twice
  end

  it "counts spending only for complete years" do
    (1..12).each { |month| create(:expense_month, deputy: deputy, year: 2025, month: month, total_cents: 1_000) }
    create(:expense_month, deputy: deputy, year: 2026, month: 1)

    expect(DeputySummaryInputQuery.call(deputy.id)["spending_by_year_brl"]).to eq([ { "year" => 2025, "total" => 120 } ])
  end

  it "writes nothing for a hidden summary or a deputy with no votes or bills" do
    deputy.update!(ai_summary_hidden: true)
    GenerateAiSummaryJob.perform_now(deputy.id)
    GenerateAiSummaryJob.perform_now(create(:deputy).id)

    expect(client).not_to have_received(:summarize)
  end

  it "waits and keeps its place while the circuit is open" do
    allow(client).to receive(:summarize).and_raise(Claude::CircuitOpen.new(60))

    GenerateAiSummaryJob.perform_now(deputy.id)

    expect(GenerateAiSummaryJob).to have_been_enqueued.with(deputy.id).once
  end

  it "moves on when the text is rejected" do
    following = create(:deputy)
    allow(client).to receive(:summarize).and_raise(Claude::Rejected, "refused")

    GenerateAiSummaryJob.perform_now(deputy.id)

    expect(GenerateAiSummaryJob).to have_been_enqueued.with(following.id, nil)
  end

  it "keeps one chain alive: a run still waiting out an outage stops when the next day's starts" do
    allow(client).to receive(:summarize).and_raise(Claude::CircuitOpen.new(3600))
    StartAiSummariesJob.perform_now
    StartAiSummariesJob.perform_now
    old_run, new_run = enqueued_jobs.map { |job| job["arguments"].last }
    clear_enqueued_jobs

    GenerateAiSummaryJob.perform_now(deputy.id, old_run)
    expect(client).not_to have_received(:summarize)
    expect(GenerateAiSummaryJob).not_to have_been_enqueued

    GenerateAiSummaryJob.perform_now(deputy.id, new_run)
    expect(GenerateAiSummaryJob).to have_been_enqueued.with(deputy.id, new_run).once
  end

  it "covers only active deputies" do
    former = create(:deputy, :former)
    on_leave = create(:deputy, situation: "Licença", legislature: create(:legislature))
    deputy.update!(situation: "Fim de Mandato")

    StartAiSummariesJob.perform_now
    expect(GenerateAiSummaryJob).to have_been_enqueued.with(on_leave.id, kind_of(String))

    GenerateAiSummaryJob.perform_now(former.id)
    GenerateAiSummaryJob.perform_now(deputy.id)
    expect(client).not_to have_received(:summarize)
  end

  it "does nothing without an API key" do
    allow(Claude::Client).to receive(:configured?).and_return(false)

    StartAiSummariesJob.perform_now

    expect(GenerateAiSummaryJob).not_to have_been_enqueued
  end
end
