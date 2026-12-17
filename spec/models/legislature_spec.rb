require "rails_helper"

RSpec.describe Legislature do
  it "imports /legislaturas idempotently" do
    body = { "dados" => [ { "id" => 57, "dataInicio" => "2023-02-01", "dataFim" => "2027-01-31" } ] }

    2.times { described_class.import_page(body) }

    expect(described_class.count).to eq(1)
    expect(described_class.last).to have_attributes(external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31))
  end
end
