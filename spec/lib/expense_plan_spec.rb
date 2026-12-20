require "rails_helper"

RSpec.describe ExpensePlan do
  let(:today) { Date.new(2026, 12, 20) }
  let!(:deputy) { create(:deputy) }

  before { create(:legislature, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }

  before { create(:office_period, deputy: deputy, started_on: Date.new(2026, 9, 15), ended_on: nil) }

  def months(limit = 50, window: :current) = described_class.call(limit: limit, window: window, today: today).map { |i| [ i.year, i.month ] }

  it "lists the months in office, newest first" do
    expect(months).to eq([ [ 2026, 12 ], [ 2026, 11 ], [ 2026, 10 ], [ 2026, 9 ] ])
  end

  it "respects the limit" do
    expect(months(2)).to eq([ [ 2026, 12 ], [ 2026, 11 ] ])
  end

  it "skips deputies never in office, and those only in office before this legislature" do
    create(:deputy)
    create(:office_period, deputy: create(:deputy), started_on: Date.new(2020, 1, 1), ended_on: Date.new(2020, 2, 10))

    expect(described_class.call(limit: 500, window: :current, today: today).map(&:deputy).uniq).to eq([ deputy ])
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
    expect(described_class.call(limit: 10_000, window: :history, today: today).map(&:year).min).to eq(2009)
  end

  describe "windows" do
    before { create(:office_period, deputy: deputy, started_on: Date.new(2022, 11, 20), ended_on: Date.new(2023, 3, 10)) }

    it "splits at the start of the current legislature" do
      expect(months(50, window: :current)).to eq([ [ 2026, 12 ], [ 2026, 11 ], [ 2026, 10 ], [ 2026, 9 ], [ 2023, 3 ], [ 2023, 2 ] ])
      expect(months(50, window: :history)).to eq([ [ 2023, 1 ], [ 2022, 12 ], [ 2022, 11 ] ])
    end
  end

  describe ".next_for" do
    it "gives one deputy's newest missing month in the window, and nil when complete" do
      plan = ->(window = :current) { described_class.next_for(deputy, window: window, today: today) }
      expect(plan.call).to have_attributes(deputy: deputy, year: 2026, month: 12)

      create(:expense_month, deputy: deputy, year: 2026, month: 12)
      expect(plan.call.month).to eq(11)
      [ 11, 10, 9 ].each { |m| create(:expense_month, deputy: deputy, year: 2026, month: m) }
      expect(plan.call).to be_nil
      expect(plan.call(:history)).to be_nil
    end

    it "refreshes recent months weekly, never old ones" do
      create(:expense_month, deputy: deputy, year: 2026, month: 12, fetched_at: 8.days.ago)
      create(:expense_month, deputy: deputy, year: 2026, month: 11, fetched_at: 1.day.ago)
      create(:expense_month, deputy: deputy, year: 2026, month: 10, fetched_at: 1.day.ago)
      create(:expense_month, deputy: deputy, year: 2026, month: 9, fetched_at: 100.days.ago)

      expect(described_class.next_for(deputy, window: :current, today: today).month).to eq(12)
    end
  end

  describe ".months_in_office" do
    it "expands the periods into months up to today" do
      periods = [ build(:office_period, started_on: Date.new(2026, 10, 31), ended_on: Date.new(2026, 11, 2)) ]
      expect(described_class.months_in_office(periods, today: today)).to eq([ [ 2026, 10 ], [ 2026, 11 ] ])
    end
  end
end
