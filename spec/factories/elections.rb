FactoryBot.define do
  factory :candidacy do
    election_year { 2022 }
    sequence(:sequential) { |n| 250_001_000_000 + n }
    state_abbreviation { "SP" }
    sequence(:name) { |n| "CANDIDATO TESTE #{n}" }
    ballot_name { "TESTE" }
    ballot_number { 1234 }
    office_code { 6 }
    office { "DEPUTADO FEDERAL" }
    party_number { 13 }
    party_identifier { "PT" }
    party_name { "Partido dos Trabalhadores" }
    situation { "DEFERIDO" }
    result { "ELEITO POR QP" }
  end

  factory :declared_asset do
    candidacy
    sequence(:order_number) { |n| n }
    type_code { 13 }
    type_name { "Terreno" }
    description { "UM TERRENO NA RUA SEIS" }
    value_cents { 2_000_000 }
    imported_at { Time.current }
  end

  factory :election_file do
    election_year { 2022 }
    kind { :candidacies }
    url { "https://cdn.tse.jus.br/estatistica/sead/odsele/consulta_cand/consulta_cand_#{election_year}.zip" }
  end
end
