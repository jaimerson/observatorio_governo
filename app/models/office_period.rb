# A stretch in which a deputy was exercising the mandate (see OfficePeriodImporter).
class OfficePeriod < ApplicationRecord
  belongs_to :deputy

  validates :started_on, presence: true

  # Days in office; an open period runs until `today`. Both ends count.
  def days(today: Date.current)
    ((ended_on || today) - started_on).to_i + 1
  end
end
