# One line of the assets a candidate declared to the electoral court when registering a candidacy (see AssetImporter).
# The value is what the candidate declared, usually the acquisition cost, not a market value. In cents of Real.
class DeclaredAsset < ApplicationRecord
  belongs_to :candidacy

  scope :biggest_first, -> { order(value_cents: :desc, order_number: :asc) }
end
