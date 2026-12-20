require "rails_helper"

RSpec.describe ExpensePlan do
  let(:today) { Date.new(2026, 12, 20) }
  let!(:deputy) { create(:deputy) }

  before do
    create(:legislature, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31))
    create(:office_period, deputy: deputy, started_on: Date.new(2026, 9, 15), ended_on: nil)
  end

  def next_for(window = :current) = described_class.next_for(deputy, window: window, today: today)

  def fetched(year, month, at = Time.current) = create(:expense_month, deputy: deputy, year: year, month: month, fetched_at: at)

  it "gives the newest month in office that is still missing, then the one before" do
    expect(next_for).to have_attributes(deputy: deputy, year: 2026, month: 12)
    fetched(2026, 12)
    expect(next_for.month).to eq(11)
  end

  it "is nil when the window is complete" do
    [ 12, 11, 10, 9 ].each { |m| fetched(2026, m) }

    expect(next_for).to be_nil
    expect(next_for(:history)).to be_nil
  end

  it "splits the months at the start of the current legislature" do
    create(:office_period, deputy: deputy, started_on: Date.new(2022, 11, 20), ended_on: Date.new(2023, 3, 10))

    expect(next_for(:history)).to have_attributes(year: 2023, month: 1)
    fetched(2023, 1)
    expect(next_for(:history).month).to eq(12)
    [ 12, 11 ].each { |m| fetched(2022, m) }
    expect(next_for(:history)).to be_nil
    # the months of the earlier period that overlap the legislature belong to the current window
    [ 12, 11, 10, 9 ].each { |m| fetched(2026, m) }
    expect(next_for(:current)).to have_attributes(year: 2023, month: 3)
  end

  it "refreshes recent months weekly, never old ones" do
    fetched(2026, 12, 8.days.ago)
    fetched(2026, 11, 1.day.ago)
    fetched(2026, 10, 1.day.ago)
    fetched(2026, 9, 100.days.ago)

    expect(next_for.month).to eq(12)
  end

  it "ignores months before 2009 and months not yet loaded count as missing" do
    create(:office_period, deputy: deputy, started_on: Date.new(2005, 1, 1), ended_on: Date.new(2010, 1, 1))
    ExpenseMonth.where(deputy: deputy).delete_all
    (2009..2010).each { |y| (1..12).each { |m| fetched(y, m) unless y == 2010 && m > 1 } }

    expect(next_for(:history)).to be_nil
  end

  describe ".months_in_office" do
    it "expands the periods into months up to today" do
      periods = [ build(:office_period, started_on: Date.new(2026, 10, 31), ended_on: Date.new(2026, 11, 2)) ]
      expect(described_class.months_in_office(periods, today: today)).to eq([ [ 2026, 10 ], [ 2026, 11 ] ])
    end
  end
end
