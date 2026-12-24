require "rails_helper"

RSpec.describe AssetImporter do
  let(:dir) { Dir.mktmpdir }
  let!(:candidacy) { create(:candidacy, election_year: 2022, state_abbreviation: "SP", sequential: 250_001_000_001) }

  after { FileUtils.rm_rf(dir) }

  def import(rows, year: 2022) = described_class.file(year, tse_zip(dir, "bem_candidato_#{year}", TseZip::ASSET_HEADERS, rows))

  it "stores the lines, with exact cents from the decimal comma, and totals them per candidacy" do
    count = import([ asset_row, asset_row("NR_ORDEM_BEM_CANDIDATO" => 2, "VR_BEM_CANDIDATO" => "1334,36", "DS_BEM_CANDIDATO" => "CASA",
                                          "DS_TIPO_BEM_CANDIDATO" => "Casa", "CD_TIPO_BEM_CANDIDATO" => 12),
                     asset_row("NR_ORDEM_BEM_CANDIDATO" => 3, "VR_BEM_CANDIDATO" => "1.000,10", "DS_BEM_CANDIDATO" => "") ])

    expect(count).to eq(3)
    assets = candidacy.declared_assets.order(:order_number)
    expect(assets.pluck(:order_number, :type_name, :description, :value_cents)).to eq(
      [ [ 1, "Terreno", "UM TERRENO EM SÃO PAULO", 2_000_000 ], [ 2, "Casa", "CASA", 133_436 ], [ 3, "Terreno", nil, 100_010 ] ]
    )
    expect(candidacy.reload).to have_attributes(assets_total_cents: 2_233_446, assets_count: 3)
  end

  it "reads the TSE's placeholders as 0, and warns about a value that is no number instead of failing the file" do
    expect(IssueReporter).to receive(:warn).with(/1 values could not be read/, fingerprint: "tse-assets-unreadable-value")

    import([ asset_row("VR_BEM_CANDIDATO" => "#NULO"),
             asset_row("NR_ORDEM_BEM_CANDIDATO" => 2, "VR_BEM_CANDIDATO" => "dois mil"),
             asset_row("NR_ORDEM_BEM_CANDIDATO" => 3, "VR_BEM_CANDIDATO" => "9,9") ])

    expect(candidacy.declared_assets.order(:order_number).pluck(:value_cents)).to eq([ 0, 0, 990 ])
  end

  it "reads the 2006 and 2010 column name for the line number" do
    row = asset_row.except("NR_ORDEM_BEM_CANDIDATO").merge("NR_ORDEM_CANDIDATO" => 7)
    path = tse_zip(dir, "bem_candidato_2022", TseZip::ASSET_HEADERS.map { |h| h == "NR_ORDEM_BEM_CANDIDATO" ? "NR_ORDEM_CANDIDATO" : h }, [ row ])

    described_class.file(2022, path)

    expect(candidacy.declared_assets.pluck(:order_number)).to eq([ 7 ])
  end

  it "attaches lines to the candidate of the right state when sequential numbers repeat" do
    other = create(:candidacy, election_year: 2022, state_abbreviation: "RS", sequential: 250_001_000_001)

    import([ asset_row("SG_UF" => "RS", "VR_BEM_CANDIDATO" => "5,00") ])

    expect(other.declared_assets.pick(:value_cents)).to eq(500)
    expect(candidacy.declared_assets).to be_empty
  end

  it "ignores lines of candidates we do not have" do
    expect(import([ asset_row("SQ_CANDIDATO" => 999) ])).to eq(0)
  end

  it "is idempotent, and drops lines a corrected declaration no longer has" do
    import([ asset_row, asset_row("NR_ORDEM_BEM_CANDIDATO" => 2, "VR_BEM_CANDIDATO" => "100,00") ])
    import([ asset_row("VR_BEM_CANDIDATO" => "50,00") ])

    expect(candidacy.declared_assets.pluck(:order_number, :value_cents)).to eq([ [ 1, 5000 ] ])
    expect(candidacy.reload).to have_attributes(assets_total_cents: 5000, assets_count: 1)
  end

  it "gives a candidate who declared nothing a total of zero (and leaves other elections alone)" do
    elsewhere = create(:candidacy, election_year: 2018)

    import([])

    expect(candidacy.reload).to have_attributes(assets_total_cents: 0, assets_count: 0)
    expect(elsewhere.reload.assets_total_cents).to be_nil
  end

  it "keeps a removal from touching another election's lines" do
    other_year = create(:declared_asset, candidacy: create(:candidacy, election_year: 2018))

    import([ asset_row ])

    expect(DeclaredAsset.exists?(other_year.id)).to be(true)
  end
end
