class VotingProposition < ApplicationRecord
  belongs_to :voting
  belongs_to :proposition
end
