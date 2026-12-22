require "rails_helper"

RSpec.describe DeputyProjectsViewModel do
  let(:deputy) { create(:deputy) }
  let!(:legislature) { create(:legislature, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }

  def params(**values) = ActionController::Parameters.new(values)

  def authored(**attributes)
    create(:proposition, type_code: "PL", **attributes).tap { |bill| deputy.proposition_authorships.create!(proposition: bill) }
  end

  let!(:law) { authored(presented_on: Date.new(2024, 1, 1), status_code: Proposition::BECAME_LAW, status_fetched_at: Time.current) }
  let!(:senate) { authored(presented_on: Date.new(2025, 1, 1), status_code: Proposition::AWAITING_SENATE, status_fetched_at: Time.current) }
  let!(:other) { authored(presented_on: Date.new(2025, 2, 1), status_code: 915, status_fetched_at: Time.current) }
  let!(:older) { authored(presented_on: Date.new(2019, 1, 1)) }

  it "lists this legislature's bills by default, newest first, and counts those with no status yet" do
    view_model = described_class.new(deputy, params)

    expect(view_model.bills.records).to eq([ other, senate, law ])
    expect(view_model).not_to be_approved_only
    expect(view_model.unchecked).to eq(0)
  end

  it "can narrow to the approved ones (law or awaiting the Senate) and widen to every mandate" do
    expect(described_class.new(deputy, params(filtro: "aprovados")).bills.records).to eq([ senate, law ])
    all = described_class.new(deputy, params(periodo: "todos"))

    expect(all.bills.records).to include(older)
    expect(all.unchecked).to eq(1)
  end

  it "ignores anything it doesn't know" do
    expect(described_class.new(deputy, params(filtro: "x", periodo: "y"))).to have_attributes(approved_only?: false, all_time?: false)
  end
end
