# Imports a TSE "bem_candidato" file (the assets candidates declared in one election) into declared_assets, for the
# candidacies we have (CandidacyImporter runs first). Then recomputes each candidacy's total. A file is the whole
# declaration, so lines that are gone from it (a corrected declaration) are removed once it has been read in full.
class AssetImporter
  BATCH = 2000

  # Reads the ZIP at `zip_path`; returns the number of lines stored.
  def self.file(year, zip_path)
    # SQ_CANDIDATO is only unique within a state in the 2006 files.
    candidacy_ids = Candidacy.where(election_year: year).pluck(:state_abbreviation, :sequential, :id)
                             .to_h { |state, sequential, id| [ [ state, sequential ], id ] }
    started_at = Time.current
    batch = {}
    count = 0

    Tse::Archive.each_row(zip_path) do |row|
      attributes = attributes_from_row(row, candidacy_ids, started_at)
      next unless attributes

      batch[[ attributes[:candidacy_id], attributes[:order_number] ]] = attributes
      if batch.size >= BATCH
        count += store(batch.values)
        batch.clear
      end
    end
    count += store(batch.values)

    DeclaredAsset.joins(:candidacy).where(candidacies: { election_year: year }).where(imported_at: ...started_at)
                 .delete_all
    Candidacy.refresh_asset_totals(year)
    count
  end

  # Maps one CSV row to our columns, or nil if it can't be used (no candidacy of ours, or no line number).
  def self.attributes_from_row(row, candidacy_ids, imported_at)
    state = CandidacyImporter.clean(row["SG_UF"])&.first(2)
    candidacy_id = candidacy_ids[[ state, Integer(row["SQ_CANDIDATO"].to_s.strip, exception: false) ]]
    # The column is called NR_ORDEM_CANDIDATO in the 2006 and 2010 files.
    order = Integer((row["NR_ORDEM_BEM_CANDIDATO"] || row["NR_ORDEM_CANDIDATO"]).to_s.strip, exception: false)
    return unless candidacy_id && order

    {
      candidacy_id: candidacy_id, order_number: order,
      type_code: CandidacyImporter.integer(row["CD_TIPO_BEM_CANDIDATO"]),
      type_name: CandidacyImporter.clean(row["DS_TIPO_BEM_CANDIDATO"]),
      description: CandidacyImporter.clean(row["DS_BEM_CANDIDATO"]), value_cents: cents(row["VR_BEM_CANDIDATO"]),
      imported_at: imported_at
    }
  end

  # Cents of Real from the TSE's decimal comma ("20000,00"; a thousands dot is tolerated), exact. Blank is 0.
  def self.cents(value)
    text = value.to_s.strip
    return 0 if text.empty?

    text = text.delete(".") if text.include?(",")
    (BigDecimal(text.tr(",", ".")) * 100).round.to_i
  end

  def self.store(rows)
    return 0 if rows.empty?

    DeclaredAsset.upsert_all(rows, unique_by: %i[candidacy_id order_number])
    rows.size
  end
  private_class_method :store
end
