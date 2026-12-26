require "rails_helper"

# The shape of GET /partidos/{id}, numbers as strings.
RSpec.describe PartyImporter, ".detail" do
  it "keeps the counts and leaves a missing electoral number empty" do
    party = create(:party)

    described_class.detail(party, "dados" => { "numeroEleitoral" => nil,
                                               "status" => { "totalPosse" => "69", "totalMembros" => "67" } })

    expect(party.reload).to have_attributes(electoral_number: nil, members_count: 67, sworn_in_count: 69, leader: nil)
  end
end
