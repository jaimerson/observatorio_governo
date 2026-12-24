# A person running for an office in one election (TSE data, see CandidacyImporter). Stored for every candidate of
# the general elections (federal, state and Senate offices, president), so more offices can be followed later;
# for municipal elections only the ones that are one of our deputies. `deputy` is set when `cpf` matches a deputy's.
# The CPF is never rendered, indexed or logged.
class Candidacy < ApplicationRecord
  belongs_to :deputy, optional: true
  has_many :declared_assets, dependent: :delete_all

  validates :election_year, :sequential, :state_abbreviation, :name, presence: true

  # Years that have the assets we imported (a candidate who declared none has a total of 0).
  scope :declared, -> { where.not(assets_total_cents: nil) }
  scope :newest_first, -> { order(election_year: :desc, id: :desc) }

  # Ties candidacies to deputies by CPF (the deputies' arrive with their details, later than the TSE files).
  # Returns how many were linked.
  def self.link_deputies
    connection.update(<<~SQL.squish)
      UPDATE candidacies SET deputy_id = deputies.id
        FROM deputies
       WHERE candidacies.deputy_id IS NULL AND candidacies.cpf IS NOT NULL AND deputies.cpf = candidacies.cpf
    SQL
  end

  # Recomputes the totals of one election's candidacies from their assets (0 when none were declared).
  def self.refresh_asset_totals(year)
    total = "COALESCE((SELECT SUM(value_cents) FROM declared_assets WHERE candidacy_id = candidacies.id), 0)"
    count = "(SELECT COUNT(*) FROM declared_assets WHERE candidacy_id = candidacies.id)"
    # updated_at moves only when the figures do (the sitemap's lastmod reads it).
    where(election_year: year).update_all(<<~SQL.squish)
      updated_at = CASE WHEN assets_total_cents IS DISTINCT FROM #{total} OR assets_count IS DISTINCT FROM #{count}
                        THEN CURRENT_TIMESTAMP ELSE updated_at END,
      assets_total_cents = #{total}, assets_count = #{count}
    SQL
  end
end
