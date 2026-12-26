# A political party, as published by the Câmara dos Deputados open-data API
# (GET /partidos). Rows are written by PartyImporter from background jobs, never during a request.
class Party < ApplicationRecord
  has_many :deputies, dependent: :nullify
  # The party's current leader in the Câmara, set by FetchPartyDetailJob.
  belongs_to :leader, class_name: "Deputy", optional: true

  validates :external_id, presence: true, uniqueness: true
  validates :identifier, :name, presence: true

  # Ids the same party had before being renamed (config/party_former_ids.yml).
  def self.former_ids
    @former_ids ||= YAML.safe_load_file(Rails.root.join("config/party_former_ids.yml"))
                        .to_h { |id, entry| [ id, entry.fetch("former") ] }
  end

  def former_external_ids = self.class.former_ids.fetch(external_id, [])

  # Every id this party's history may carry.
  def all_external_ids = [ external_id, *former_external_ids ]

  def to_param = "#{id}-#{identifier.parameterize}"
end
