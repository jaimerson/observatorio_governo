# A deputy sat in a legislature (as a holder of the seat or as a substitute who took it up).
class LegislatureMembership < ApplicationRecord
  belongs_to :deputy
  belongs_to :legislature
end
