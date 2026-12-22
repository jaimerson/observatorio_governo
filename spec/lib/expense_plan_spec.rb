require "rails_helper"

RSpec.describe ExpensePlan do
  let(:today) { Date.new(2026, 12, 20) }
  let!(:deputy) { create(:deputy) }

  before { create(:office_period, deputy: deputy, started_on: Date.new(2026, 9, 15), ended_on: nil) }

  def next_for(window = :current, floor: nil) = described_class.next_for(deputy, window: window, floor: floor, today: today)

  def fetched(year, month, at = Time.current) = create(:expense_month, deputy: deputy, year: year, month: month, fetched_at: at)

  it "the current window is this month only" do
    expect(next_for).to have_attributes(deputy: deputy, year: 2026, month: 12)
    fetched(2026, 12)
    expect(next_for).to be_nil
  end

  it "the history window goes back from last month, newest first" do
    expect(next_for(:history)).to have_attributes(year: 2026, month: 11)
    fetched(2026, 11)
    expect(next_for(:history).month).to eq(10)
    [ 10, 9 ].each { |m| fetched(2026, m) }
    expect(next_for(:history)).to be_nil
  end

  it "stops a history batch at its floor" do
    create(:office_period, deputy: deputy, started_on: Date.new(2020, 1, 1), ended_on: Date.new(2020, 12, 31))

    expect(described_class.pending_months(deputy, window: :history, floor: Date.new(2026, 10, 1), today: today)).to eq([ [ 2026, 11 ], [ 2026, 10 ] ])
    expect(described_class.pending_months(deputy, window: :history, today: today).size).to eq(15)
  end

  it "refreshes this month weekly, never past ones" do
    fetched(2026, 12, 8.days.ago)
    fetched(2026, 11, 100.days.ago)

    expect(next_for.month).to eq(12)
    expect(next_for(:history).month).to eq(10)
  end

  it "leaves a failed month alone for a while" do
    create(:expense_month, deputy: deputy, year: 2026, month: 11, fetched_at: nil, failed_at: 1.hour.ago)
    expect(next_for(:history).month).to eq(10)

    ExpenseMonth.find_by!(deputy: deputy, year: 2026, month: 11).update!(failed_at: 7.hours.ago)
    expect(next_for(:history).month).to eq(11)
  end

  it "ignores months before 2009" do
    create(:office_period, deputy: deputy, started_on: Date.new(2005, 1, 1), ended_on: Date.new(2010, 1, 1))
    ExpenseMonth.where(deputy: deputy).delete_all
    (2009..2010).each { |y| (1..12).each { |m| fetched(y, m) unless y == 2010 && m > 1 } }
    (9..11).each { |m| fetched(2026, m) }

    expect(next_for(:history)).to be_nil
  end

  describe ".months_in_office" do
    it "expands the periods into months up to today" do
      periods = [ build(:office_period, started_on: Date.new(2026, 10, 31), ended_on: Date.new(2026, 11, 2)) ]
      expect(described_class.months_in_office(periods, today: today)).to eq([ [ 2026, 10 ], [ 2026, 11 ] ])
    end
  end

  describe ".months_for" do
    it "adds the months of legislatures the deputy sat in from before his own history starts" do
      older = create(:legislature, external_id: 53, starts_on: Date.new(2007, 2, 1), ends_on: Date.new(2011, 1, 31))
      deputy.legislature_memberships.create!(legislature: older)

      months = described_class.months_for(deputy, today: today)

      expect(months).to include([ 2009, 1 ], [ 2011, 1 ], [ 2026, 9 ], [ 2026, 12 ])
      expect(months).not_to include([ 2008, 12 ], [ 2011, 2 ])
      expect(months.size).to eq(months.uniq.size)
    end
  end
end
