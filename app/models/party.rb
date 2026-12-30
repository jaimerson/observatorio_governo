# A political party, as published by the Câmara dos Deputados open-data API
# (GET /partidos). Rows are written by PartyImporter from background jobs, never during a request.
class Party < ApplicationRecord
  # From when we ask for the parties of the past: the Chamber's first legislature.
  EARLIEST_DATE = Date.new(1826, 1, 1)

  has_many :deputies, dependent: :nullify
  # The party's current leader in the Câmara, set by FetchPartyDetailJob.
  belongs_to :leader, class_name: "Deputy", optional: true

  validates :external_id, presence: true, uniqueness: true
  validates :identifier, :name, presence: true

  # On the Câmara's current list. The others may still exist as parties: they have no deputies now.
  scope :seated, -> { where(seated: true) }
  # What a list of parties to choose from offers: the seated ones, and any a deputy of ours belongs to.
  scope :with_members, -> { seated.or(where(id: Deputy.where.not(party_id: nil).select(:party_id))) }
end
