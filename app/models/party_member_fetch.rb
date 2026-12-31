# A membership list (one party id, one legislature) that has been read to its last page.
class PartyMemberFetch < ApplicationRecord
  belongs_to :party
end
