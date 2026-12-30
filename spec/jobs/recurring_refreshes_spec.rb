require "rails_helper"

# Recurring jobs refresh deputies in office only; someone who leaves gets one final refresh.
RSpec.describe "Recurring refreshes" do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:today) { Date.new(2026, 5, 15) }

  around { |example| travel_to(today.in_time_zone + 12.hours) { example.run } }

  def left(deputy_attributes = {})
    create(:deputy, :former, **{ left_at: 1.hour.ago, history_fetched_at: 2.days.ago,
                                 propositions_fetched_at: 2.days.ago }.merge(deputy_attributes))
  end

  it "refreshes the details of deputies in office, and fetches others' only once" do
    stale = create(:deputy, details_fetched_at: 1.month.ago)
    never = create(:deputy, :former, details_fetched_at: nil)
    create(:deputy, :former, details_fetched_at: 1.year.ago)

    expect(Deputy.needing_details).to contain_exactly(stale, never)
  end

  describe "the history backfill" do
    def queued = enqueued_jobs.map { |job| job["arguments"].first }

    it "takes deputies in office first, and former ones only when none of those is left" do
      current = create(:deputy)
      former = create(:deputy, :former)

      ScheduleStatsBackfillJob.perform_now
      expect(queued).to eq([ current.external_id ])

      clear_enqueued_jobs
      current.update!(backfill_completed_at: Time.current)
      ScheduleStatsBackfillJob.perform_now
      expect(queued).to eq([ former.external_id ])
    end

    it "does not let a month that keeps failing hold the former deputies back" do
      current = create(:deputy)
      former = create(:deputy, :former)
      create(:expense_month, deputy: current, fetched_at: nil, failed_at: Time.current,
                             failures: ExpenseMonth::GIVE_UP_AFTER)
      current.update!(backfill_requested_at: Time.current)

      ScheduleStatsBackfillJob.perform_now

      expect(queued).to eq([ former.external_id ])
    end

    def collected(deputy_attributes)
      create(:deputy, :former, history_fetched_at: Time.current, propositions_fetched_at: Time.current,
                               **deputy_attributes)
    end

    it "marks a former deputy done once nothing is left, giving up on a month that keeps failing" do
      former = collected({})
      create(:office_period, deputy: former, started_on: Date.new(2026, 3, 1), ended_on: Date.new(2026, 3, 31))
      month = create(:expense_month, deputy: former, year: 2026, month: 3, fetched_at: nil,
                                     failed_at: 1.day.ago, failures: 1)

      StatsChain.finish(former, :history)
      expect(former.reload.backfill_completed_at).to be_nil

      month.update!(failures: ExpenseMonth::GIVE_UP_AFTER)
      expect(StatsChain.next_step(former, scope: StatsChain::Scope.new(:history, :auto))).to be_nil
      StatsChain.finish(former, :history)
      expect(former.reload.backfill_completed_at).to be_present
    end

    it "leaves a former deputy whose batches keep breaking off as done, after several" do
      former = collected(backfill_failures: StatsChain::MAX_BACKFILL_FAILURES - 2, history_fetched_at: nil)
      scope = StatsChain::Scope.new(:history, :auto)

      StatsChain.skip(former, scope: scope)
      expect(former.reload.backfill_completed_at).to be_nil
      StatsChain.skip(former, scope: scope)
      expect(former.reload.backfill_completed_at).to be_present
    end
  end

  describe "a deputy on temporary leave" do
    let!(:legislature) { create(:legislature, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }
    let(:client) { instance_double(Camara::Client) }

    before { allow(Camara::Client).to receive(:new).and_return(client) }

    def read(deputy, situation)
      allow(client).to receive(:deputy).and_return(
        "dados" => { "id" => deputy.external_id, "ultimoStatus" => { "situacao" => situation, "idLegislatura" => legislature.external_id } }
      )
      FetchDeputyDetailJob.perform_now(deputy.external_id)
      deputy.reload
    end

    it "stays in the recurring jobs, with no final refresh until they stop being active" do
      deputy = create(:deputy, legislature: legislature, details_fetched_at: 1.month.ago)

      read(deputy, "Licença")
      expect(deputy).to have_attributes(active?: true, left_at: nil)
      deputy.update!(details_fetched_at: 1.month.ago)
      expect(Deputy.needing_details).to eq([ deputy ])
      expect(StatsChain.pass).to eq([ deputy ])

      read(deputy, "Fim de Mandato")
      expect(deputy.left_at).to be_present
      expect(deputy).to be_final_refresh_due
    end

    it "is read once more when the legislature ends, and gets the final refresh then" do
      deputy = create(:deputy, situation: "Licença", legislature: legislature,
                               details_fetched_at: Date.new(2027, 1, 20))

      travel 9.months
      create(:legislature, starts_on: Date.new(2027, 2, 1), ends_on: Date.new(2031, 1, 31))

      expect(Deputy.active).to be_empty
      expect(Deputy.needing_details).to eq([ deputy ])
      read(deputy, "Fim de Mandato")
      expect(deputy).to be_final_refresh_due
    end
  end

  it "passes over former deputies, except those owed a final refresh" do
    current = create(:deputy)
    just_left = left
    create(:deputy, :former)
    left(final_refreshed_at: 1.minute.ago)
    left(left_at: 2.months.ago)
    create(:office_period, deputy: create(:deputy, :former))

    expect(StatsChain.pass).to contain_exactly(current, just_left)
  end

  it "reads history, bills and the last two months of spending again for someone who left" do
    deputy = left
    create(:expense_month, deputy: deputy, year: 2026, month: 5, fetched_at: 1.week.ago)

    expect(StatsChain.next_step(deputy).kind).to eq(:history)
    deputy.update!(history_fetched_at: Time.current)
    create(:office_period, deputy: deputy, ended_on: Date.new(2026, 5, 10))
    expect(StatsChain.next_step(deputy).kind).to eq(:propositions)
    deputy.update!(propositions_fetched_at: Time.current)

    expect(StatsChain.next_step(deputy)).to have_attributes(kind: :expenses, arguments: [ deputy.external_id, 2026, 5 ])
    deputy.expense_months.find_by!(month: 5).update!(fetched_at: Time.current)
    expect(StatsChain.next_step(deputy)).to have_attributes(kind: :expenses, arguments: [ deputy.external_id, 2026, 4 ])
    create(:expense_month, deputy: deputy, year: 2026, month: 4, fetched_at: Time.current)

    StatsChain.advance(deputy)

    expect(deputy.reload.final_refreshed_at).to be_present
    expect(StatsChain.pass).to be_empty
  end

  describe "the time in office of someone who left" do
    def history(*entries)
      { "dados" => entries.map { |date, status| { "dataHora" => "#{date}T12:00", "situacao" => status } } }
    end

    it "ends when we saw them leave while their history still says they serve, and so do the months reread" do
      deputy = left
      OfficePeriodImporter.history(deputy, history([ "2019-02-01", "Exercício" ], [ "2020-06-30", "Vacância" ],
                                                   [ "2023-02-01", "Exercício" ]))

      expect(deputy.office_periods.order(:started_on).last.ended_on).to eq(today)
      expect(StatsChain.final_months(deputy)).to eq([ Date.new(2026, 5, 1), Date.new(2026, 4, 1) ])
    end

    it "is closed as soon as their details say they left" do
      deputy = create(:deputy, details_fetched_at: 1.day.ago)
      period = create(:office_period, deputy: deputy, started_on: Date.new(2023, 2, 1), ended_on: nil)
      deputy.update!(situation: "Fim de Mandato", left_at: Time.current)

      deputy.close_open_office_periods

      expect(period.reload.ended_on).to eq(today)
    end
  end

  it "does not ask again at once for the votes of a voting that just failed" do
    deputy = create(:deputy)
    create(:voting, votes_missing: [ deputy.external_id ], votes_failed_at: Time.current)

    expect { RefetchVotesJob.perform_now }.not_to have_enqueued_job
  end

  it "forgets a month's failures once it is fetched" do
    deputy = create(:deputy)
    month = create(:expense_month, deputy: deputy, year: 2026, month: 4, failed_at: 1.day.ago, failures: 2)

    ExpenseImporter.page(deputy, 2026, 4, 1, { "dados" => [], "links" => [] })

    expect(month.reload).to have_attributes(failed_at: nil, failures: 0)
  end

  it "keeps retrying an active deputy's failing month while former ones are collected" do
    current = create(:deputy)
    former = create(:deputy, :former)
    create(:expense_month, deputy: current, fetched_at: nil, failed_at: 1.day.ago,
                           failures: ExpenseMonth::GIVE_UP_AFTER)

    ScheduleStatsBackfillJob.perform_now

    expect(enqueued_jobs.map { |job| job["arguments"].first }).to eq([ current.external_id, former.external_id ])
  end

  it "tries again the next day when a month of the final refresh failed" do
    deputy = left(history_fetched_at: Time.current, propositions_fetched_at: Time.current)
    create(:expense_month, deputy: deputy, year: 2026, month: 5, fetched_at: nil, failed_at: Time.current)
    create(:expense_month, deputy: deputy, year: 2026, month: 4, fetched_at: Time.current)

    StatsChain.advance(deputy)

    expect(deputy.reload.final_refreshed_at).to be_nil
    travel 1.day
    expect(StatsChain.next_step(deputy).kind).to eq(:expenses)
  end
end
