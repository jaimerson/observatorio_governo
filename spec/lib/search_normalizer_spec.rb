require "rails_helper"

RSpec.describe SearchNormalizer do
  {
    "Nikolas" => "nicolas", "Thiago Souza" => "tiago sousa", "Raphael" => "rafael", "Wellington" => "velington",
    "Christian" => "cristian", "Helena" => "elena", "Queiroz" => "ceiros", "Yasmin" => "iasmin",
    "Chico Milho Nunho" => "chico milho nunho", "  Natália  D'Ávila " => "natalia d avila", nil => ""
  }.each do |text, expected|
    it "normalises #{text.inspect} to #{expected.inspect}" do
      expect(described_class.call(text)).to eq(expected)
    end
  end

  it "leaves short words of a query as typed" do
    expect(described_class.query("Wagner PP")).to eq("vagner pp")
  end

  it "agrees with the generated columns of deputies" do
    names = [ "Nikolas Ferreira", "Natália Bonavides", "Thiago de Souza", "Phelippe Kaynã Queiroz", "Helô Hahn",
              "Christianne Yared", "Zé Wilson \"Chiquinho\"", "João  D'Ávila Jr.", "ÇÃÉÏÕÜÑ Ýÿ 2", "Aécio Hugo" ]
    deputies = names.map { |name| create(:deputy, name: name, electoral_name: "#{name.reverse} Ph") }

    deputies.each do |deputy|
      text = "#{deputy.name} #{deputy.electoral_name}"
      expect(Deputy.where(id: deputy.id).pick(:search_folded, :search_normalized))
        .to eq([ described_class.fold(text), described_class.call(text) ])
    end
  end

  it "computes the same over any column expression, for the state name" do
    create(:state, abbreviation: "SP", name: "São Paulo")

    expect(State.pick(Arel.sql(described_class.call_sql("name")))).to eq(described_class.call("São Paulo"))
  end
end
