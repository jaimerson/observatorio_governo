# Imports a TSE "consulta_cand" file (the candidates of one election) into candidacies. The files differ a little from
# year to year (columns come and go), so values are read by header name and a missing one is just nil.
#
# General elections: every candidate is kept. Municipal elections: only those whose CPF is a deputy's (a deputy
# may have run for mayor or councillor before), so the data of millions of private people is not copied.
# The CPF is kept (11 digits) only to tie a candidacy to a deputy: like deputies.cpf it is never rendered, indexed
# or logged. Not stored: e-mail, voter registration, race, birth date.
class CandidacyImporter
  BATCH = 2000
  NOT_A_VALUE = /\A(#NULO|#NE|#NI)\z/

  # What an existing row may have changed (never the deputy link or the asset totals, kept by their own steps).
  UPDATE_COLUMNS = %i[cpf name ballot_name ballot_number office_code office state_abbreviation electoral_unit_code
                      electoral_unit_name party_number party_identifier party_name situation result round].freeze

  # Reads the ZIP at `zip_path`; returns the number of candidacies stored.
  def self.file(year, zip_path)
    everyone = ElectionFile.general_year?(year)
    cpfs = everyone ? nil : Deputy.where.not(cpf: nil).pluck(:cpf).to_set
    batch = {}
    runoff = {} # second-round rows go last, so a candidate's final result is the one kept
    count = 0

    Tse::Archive.each_row(zip_path) do |row|
      attributes = attributes_from_row(row, year)
      next unless attributes && (everyone || cpfs.include?(attributes[:cpf]))

      key = [ attributes[:state_abbreviation], attributes[:sequential] ]
      (attributes[:round] > 1 ? runoff : batch)[key] = attributes
      if batch.size >= BATCH
        count += store(batch.values)
        batch.clear
      end
    end
    count += store(batch.values) + store(runoff.values)
    Candidacy.link_deputies
    count
  end

  # Maps one CSV row (the TSE's Portuguese column names) to our columns, or nil if it can't be used.
  def self.attributes_from_row(row, year)
    sequential = Integer(row["SQ_CANDIDATO"].to_s.strip, exception: false)
    name = clean(row["NM_CANDIDATO"])
    state = clean(row["SG_UF"])&.first(2)
    return unless sequential && name && state

    cpf = row["NR_CPF_CANDIDATO"].to_s.strip
    {
      election_year: year, sequential: sequential, cpf: (cpf if cpf.match?(/\A\d{11}\z/)), name: name,
      ballot_name: clean(row["NM_URNA_CANDIDATO"]), ballot_number: integer(row["NR_CANDIDATO"]),
      office_code: integer(row["CD_CARGO"]), office: clean(row["DS_CARGO"]),
      state_abbreviation: state, electoral_unit_code: clean(row["SG_UE"]),
      electoral_unit_name: clean(row["NM_UE"]), party_number: integer(row["NR_PARTIDO"]),
      party_identifier: clean(row["SG_PARTIDO"]), party_name: clean(row["NM_PARTIDO"]),
      situation: clean(row["DS_SITUACAO_CANDIDATURA"]), result: clean(row["DS_SIT_TOT_TURNO"]),
      round: integer(row["NR_TURNO"]) || 1
    }
  end

  def self.clean(value)
    text = value.to_s.strip
    text unless text.empty? || text.match?(NOT_A_VALUE)
  end

  def self.integer(value) = Integer(value.to_s.strip, exception: false)

  def self.store(rows)
    return 0 if rows.empty?

    Candidacy.upsert_all(rows, unique_by: %i[election_year state_abbreviation sequential], update_only: UPDATE_COLUMNS)
    rows.size
  end
  private_class_method :store
end
