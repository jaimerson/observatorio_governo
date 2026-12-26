# A political party, as published by the Câmara dos Deputados open-data API
# (GET /partidos). Rows are written by PartyImporter from background jobs, never during a request.
class Party < ApplicationRecord
  has_many :deputies, dependent: :nullify
  # The party's current leader in the Câmara, set by FetchPartyDetailJob.
  belongs_to :leader, class_name: "Deputy", optional: true

  validates :external_id, presence: true, uniqueness: true
  validates :identifier, :name, presence: true

  def to_param = "#{id}-#{identifier.parameterize}"
end
