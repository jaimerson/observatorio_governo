# How one deputy voted in one voting.
class Vote < ApplicationRecord
  belongs_to :voting
  belongs_to :deputy

  validates :choice, presence: true

  scope :newest_first, -> { joins(:voting).merge(Voting.newest_first) }
end
