# A voting held in the Câmara (GET /votacoes). Its bills are in `propositions`, shared with the bills
# deputies authored: a bill is one row however many votings or authors point at it.
class Voting < ApplicationRecord
  has_many :voting_propositions, dependent: :delete_all
  has_many :propositions, through: :voting_propositions
  has_many :votes, dependent: :delete_all

  validates :external_id, :voted_on, :registered_at, presence: true
  # The id goes into a URL path: only the API's own shape ("2579088-31") is accepted.
  validates :external_id, format: { with: /\A\d+-\d+\z/ }

  scope :newest_first, -> { order(registered_at: :desc, id: :desc) }
  scope :votes_pending, -> { where(votes_fetched_at: nil) }
  scope :in_month, ->(year, month) { where(voted_on: Date.new(year, month, 1)..Date.new(year, month, -1)) }
end
