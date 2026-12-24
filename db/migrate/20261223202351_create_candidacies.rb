# One person running for one office in one election, from the TSE's "consulta_cand" files (see
# CandidacyImporter). `cpf` is how a candidacy is tied to a deputy (we keep it like deputies.cpf: never render,
# index or log it). Only what we may use is stored: no e-mail, voter registration, race or birth date.
class CreateCandidacies < ActiveRecord::Migration[8.1]
  def change
    create_table :candidacies do |t|
      t.integer :election_year, limit: 2, null: false
      t.bigint :sequential, null: false # SQ_CANDIDATO: unique within an election (in 2006, only within a state)
      t.references :deputy, foreign_key: { on_delete: :nullify }
      t.string :cpf, limit: 11
      t.string :name, null: false
      t.string :ballot_name
      t.integer :ballot_number
      t.integer :office_code, limit: 2
      t.string :office
      t.string :state_abbreviation, limit: 2, null: false # SG_UF; "BR" for president
      t.string :electoral_unit_code # a state, or a municipality's TSE code
      t.string :electoral_unit_name
      t.integer :party_number, limit: 2
      t.string :party_identifier
      t.string :party_name
      t.string :situation # DS_SITUACAO_CANDIDATURA
      t.string :result # DS_SIT_TOT_TURNO: elected, alternate, not elected...
      t.integer :round, limit: 2, null: false, default: 1
      t.bigint :assets_total_cents # nil until the year's assets file was imported
      t.integer :assets_count, null: false, default: 0
      t.timestamps
    end

    add_index :candidacies, %i[election_year state_abbreviation sequential], unique: true
    add_index :candidacies, :cpf
    add_index :candidacies, %i[election_year office_code]
  end
end
