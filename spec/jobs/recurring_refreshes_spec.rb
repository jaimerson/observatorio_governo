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

  it "walks the history of deputies in office only" do
    current = create(:deputy)
    former = create(:deputy, :former)

    expect { ScheduleStatsBackfillJob.perform_now }.to have_enqueued_job(FetchDeputyBackfillJob)
      .with(current.external_id).once
    expect(former.reload.backfill_requested_at).to be_nil
    expect(enqueued_jobs.size).to eq(1)
  end

  it "passes over former deputies, except those owed a final refresh" do
    current = create(:deputy)
    just_left = left
    create(:deputy, :former)
    left(final_refreshed_at: 1.minute.ago)
    left(left_at: 2.months.ago)
    create(:office_period, deputy: create(:deputy, :former))

    expect(Deputy.in_stats_pass).to contain_exactly(current, just_left)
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
    expect(Deputy.in_stats_pass).to be_empty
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
