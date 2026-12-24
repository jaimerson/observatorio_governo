require "zip"

# Builds a ZIP like the TSE's (a *_BRASIL.csv, ISO-8859-1, ";"-separated, every value quoted) from rows of hashes.
module TseZip
  CANDIDACY_HEADERS = %w[ANO_ELEICAO NR_TURNO SG_UF SG_UE NM_UE CD_CARGO DS_CARGO SQ_CANDIDATO NR_CANDIDATO NM_CANDIDATO
                         NM_URNA_CANDIDATO NR_CPF_CANDIDATO NR_PARTIDO SG_PARTIDO NM_PARTIDO DS_SITUACAO_CANDIDATURA
                         DS_SIT_TOT_TURNO].freeze
  ASSET_HEADERS = %w[ANO_ELEICAO SG_UF SG_UE SQ_CANDIDATO NR_ORDEM_BEM_CANDIDATO CD_TIPO_BEM_CANDIDATO DS_TIPO_BEM_CANDIDATO
                     DS_BEM_CANDIDATO VR_BEM_CANDIDATO].freeze

  def tse_zip(dir, name, headers, rows)
    csv = ([ headers ] + rows.map { |row| headers.map { |h| row[h] } }).map do |line|
      line.map { |value| %("#{value.to_s.gsub('"', '""')}") }.join(";")
    end.join("\r\n") + "\r\n"
    path = File.join(dir, "#{name}.zip")
    Zip::OutputStream.open(path) do |zip|
      zip.put_next_entry("#{name}_BRASIL.csv")
      zip.write(csv.encode("ISO-8859-1"))
      zip.put_next_entry("leiame.pdf")
      zip.write("not a csv")
    end
    path
  end

  def candidacy_row(**values)
    { "ANO_ELEICAO" => 2022, "NR_TURNO" => 1, "SG_UF" => "SP", "SG_UE" => "SP", "NM_UE" => "SÃO PAULO", "CD_CARGO" => 6,
      "DS_CARGO" => "DEPUTADO FEDERAL", "SQ_CANDIDATO" => 250_001_000_001, "NR_CANDIDATO" => 1313,
      "NM_CANDIDATO" => "MARIA DA SILVA", "NM_URNA_CANDIDATO" => "MARIA", "NR_CPF_CANDIDATO" => "12345678901",
      "NR_PARTIDO" => 13, "SG_PARTIDO" => "PT", "NM_PARTIDO" => "Partido dos Trabalhadores",
      "DS_SITUACAO_CANDIDATURA" => "DEFERIDO", "DS_SIT_TOT_TURNO" => "ELEITO POR QP" }.merge(values.transform_keys(&:to_s))
  end

  def asset_row(**values)
    { "ANO_ELEICAO" => 2022, "SG_UF" => "SP", "SG_UE" => "SP", "SQ_CANDIDATO" => 250_001_000_001,
      "NR_ORDEM_BEM_CANDIDATO" => 1, "CD_TIPO_BEM_CANDIDATO" => 13, "DS_TIPO_BEM_CANDIDATO" => "Terreno",
      "DS_BEM_CANDIDATO" => "UM TERRENO EM SÃO PAULO", "VR_BEM_CANDIDATO" => "20000,00" }.merge(values.transform_keys(&:to_s))
  end
end

RSpec.configure { |config| config.include TseZip }
