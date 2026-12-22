require "rails_helper"

RSpec.describe DeputyExpensesViewModel do
  let(:deputy) { create(:deputy) }

  def params(**values) = ActionController::Parameters.new(values)

  def month(year, number) = create(:expense_month, deputy: deputy, year: year, month: number, fetched_at: Time.current)

  it "is empty until a month has been fetched" do
    create(:expense_month, deputy: deputy, year: 2026, month: 12, fetched_at: nil)

    expect(described_class.new(deputy, params)).to be_empty
  end

  it "shows the newest month by default, with its older neighbour and no newer one" do
    month(2026, 10)
    newest = month(2026, 12)
    older = month(2026, 11)

    view_model = described_class.new(deputy, params)

    expect(view_model.month).to eq(newest)
    expect(view_model.older).to eq(older)
    expect(view_model.newer).to be_nil
  end

  it "shows the month asked for, with neighbours on both sides, and falls back for one we don't have" do
    month(2026, 10)
    asked = month(2026, 11)
    month(2026, 12)

    expect(described_class.new(deputy, params(ano: "2026", mes: "11")))
      .to have_attributes(month: asked, newer: have_attributes(month: 12), older: have_attributes(month: 10))
    expect(described_class.new(deputy, params(ano: "1999", mes: "1")).month.month).to eq(12)
  end

  it "pages the documents of the month, newest first" do
    expense_month = month(2026, 12)
    35.times { |n| expense_month.expenses.create!(page: 1, issued_on: Date.new(2026, 12, 1) + (n % 28), document_cents: 100) }

    expect(described_class.new(deputy, params(pagina: "2")).expenses.records.size).to eq(5)
  end
end
