require "rails_helper"

RSpec.describe CandidacyImporter do
  let(:dir) { Dir.mktmpdir }

  after { FileUtils.rm_rf(dir) }

  def import(year, rows) = described_class.file(year, tse_zip(dir, "consulta_cand_#{year}", TseZip::CANDIDACY_HEADERS, rows))

  it "stores every candidate of a general election, read from the ISO-8859-1 CSV" do
    count = import(2022, [ candidacy_row, candidacy_row("SQ_CANDIDATO" => 250_001_000_002, "NM_CANDIDATO" => "JOÃO DA CONCEIÇÃO",
                                                       "NR_CPF_CANDIDATO" => "-4", "DS_SIT_TOT_TURNO" => "#NULO") ])

    expect(count).to eq(2)
    maria = Candidacy.find_by!(sequential: 250_001_000_001)
    expect(maria).to have_attributes(election_year: 2022, name: "MARIA DA SILVA", ballot_name: "MARIA", ballot_number: 1313,
                                     office_code: 6, office: "DEPUTADO FEDERAL", state_abbreviation: "SP", party_number: 13,
                                     party_identifier: "PT", situation: "DEFERIDO", result: "ELEITO POR QP", cpf: "12345678901")
    joao = Candidacy.find_by!(sequential: 250_001_000_002)
    expect(joao).to have_attributes(name: "JOÃO DA CONCEIÇÃO", cpf: nil, result: nil)
  end

  it "is idempotent and keeps what other steps set" do
    import(2022, [ candidacy_row ])
    deputy = create(:deputy, cpf: "12345678901")
    Candidacy.link_deputies
    Candidacy.update_all(assets_total_cents: 500, assets_count: 2)

    import(2022, [ candidacy_row("NM_URNA_CANDIDATO" => "MARIA S.") ])

    expect(Candidacy.count).to eq(1)
    expect(Candidacy.first).to have_attributes(ballot_name: "MARIA S.", deputy_id: deputy.id, assets_total_cents: 500, assets_count: 2)
  end

  it "keeps the second round's row when a candidate ran in both, wherever it is in the file" do
    import(2022, [ candidacy_row("NR_TURNO" => 2, "DS_SIT_TOT_TURNO" => "ELEITO"),
                   candidacy_row("NR_TURNO" => 1, "DS_SIT_TOT_TURNO" => "2º TURNO") ])

    expect(Candidacy.count).to eq(1)
    expect(Candidacy.first).to have_attributes(round: 2, result: "ELEITO")
  end

  it "tells apart candidates whose sequential number repeats in another state (as in 2006)" do
    import(2006, [ candidacy_row("SG_UF" => "RR", "NM_CANDIDATO" => "A"), candidacy_row("SG_UF" => "RS", "NM_CANDIDATO" => "B") ])

    expect(Candidacy.order(:name).pluck(:name, :state_abbreviation)).to eq([ %w[A RR], %w[B RS] ])
  end

  it "skips rows it cannot use" do
    import(2022, [ candidacy_row("SQ_CANDIDATO" => "x"), candidacy_row("NM_CANDIDATO" => ""), candidacy_row("SG_UF" => "#NE") ])

    expect(Candidacy.count).to eq(0)
  end

  it "ties candidacies to deputies by CPF" do
    deputy = create(:deputy, cpf: "12345678901")
    import(2022, [ candidacy_row, candidacy_row("SQ_CANDIDATO" => 250_001_000_002, "NR_CPF_CANDIDATO" => "99999999999") ])

    expect(Candidacy.where.not(deputy_id: nil).pluck(:deputy_id)).to eq([ deputy.id ])
  end

  it "keeps only the deputies' own candidacies for a municipal election" do
    deputy = create(:deputy, cpf: "12345678901")

    count = import(2020, [ candidacy_row("DS_CARGO" => "PREFEITO", "SQ_CANDIDATO" => 1),
                           candidacy_row("DS_CARGO" => "VEREADOR", "SQ_CANDIDATO" => 2, "NR_CPF_CANDIDATO" => "99999999999") ])

    expect(count).to eq(1)
    expect(Candidacy.pluck(:office, :deputy_id)).to eq([ [ "PREFEITO", deputy.id ] ])
  end

  it "stores no e-mail, voter registration, race or birth date (the columns do not exist)" do
    expect(Candidacy.column_names).not_to include("email", "voter_id", "race", "birth_date", "title")
  end
end
