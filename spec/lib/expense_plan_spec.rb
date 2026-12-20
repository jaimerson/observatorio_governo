require "rails_helper"

RSpec.describe ExpensePlan do
  let(:today) { Date.new(2026, 12, 20) }
  let!(:deputy) { create(:deputy) }

  before { create(:office_period, deputy: deputy, started_on: Date.new(2026, 9, 15), ended_on: nil) }

  def months(limit = 50) = described_class.call(limit: limit, today: today).map { |i| [ i.year, i.month ] }

  it "lists the months in office, newest first" do
    expect(months).to eq([ [ 2026, 12 ], [ 2026, 11 ], [ 2026, 10 ], [ 2026, 9 ] ])
  end

  it "respects the limit" do
    expect(months(2)).to eq([ [ 2026, 12 ], [ 2026, 11 ] ])
  end

  it "skips months outside the periods and deputies never in office" do
    create(:deputy)
    create(:office_period, deputy: create(:deputy), started_on: Date.new(2020, 1, 1), ended_on: Date.new(2020, 2, 10))

    expect(described_class.call(limit: 500, today: today).map(&:deputy).uniq.size).to eq(2)
  end

  it "does not repeat an old month once it is fetched, but refreshes recent ones weekly" do
    create(:expense_month, deputy: deputy, year: 2026, month: 9, fetched_at: 1.day.ago)   # old month: done for good
    create(:expense_month, deputy: deputy, year: 2026, month: 12, fetched_at: 1.day.ago)  # recent, fresh
    create(:expense_month, deputy: deputy, year: 2026, month: 11, fetched_at: 8.days.ago) # recent, stale

    expect(months).to eq([ [ 2026, 11 ], [ 2026, 10 ] ])
  end

  it "does not queue a month whose job is already in flight" do
    ExpenseMonth.claim(deputy, 2026, 12)
    expect(months).not_to include([ 2026, 12 ])

    ExpenseMonth.where(deputy: deputy, year: 2026, month: 12).update_all(requested_at: 2.hours.ago)
    expect(months).to include([ 2026, 12 ])
  end

  it "never goes before 2009" do
    create(:office_period, deputy: deputy, started_on: Date.new(2005, 1, 1), ended_on: Date.new(2010, 1, 1))
    expect(described_class.call(limit: 10_000, today: today).map(&:year).min).to eq(2009)
  end

  describe ".months_in_office" do
    it "expands the periods into months up to today" do
      periods = [ build(:office_period, started_on: Date.new(2026, 10, 31), ended_on: Date.new(2026, 11, 2)) ]
      expect(described_class.months_in_office(periods, today: today)).to eq([ [ 2026, 10 ], [ 2026, 11 ] ])
    end
  end
end
