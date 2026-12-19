require "rails_helper"

RSpec.describe StateImporter do
  it "humanizes API names, keeping small words lowercase" do
    expect(described_class.humanize("RIO GRANDE DO NORTE")).to eq("Rio Grande do Norte")
    expect(described_class.humanize("ESPÍRITO SANTO")).to eq("Espírito Santo")
    expect(described_class.humanize("DISTRITO FEDERAL")).to eq("Distrito Federal")
  end

  it "imports the /referencias/uf body idempotently" do
    body = { "dados" => [ { "cod" => "20", "sigla" => "SP", "nome" => "SÃO PAULO", "descricao" => "" } ] }

    2.times { described_class.all(body) }

    expect(State.pluck(:external_id, :abbreviation, :name)).to eq([ [ 20, "SP", "São Paulo" ] ])
  end
end
