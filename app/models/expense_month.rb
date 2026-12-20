# One deputy's quota spending in one month (see ExpenseImporter). Amounts are in cents of Real.
class ExpenseMonth < ApplicationRecord
  belongs_to :deputy

  validates :year, :month, presence: true

  scope :fetched, -> { where.not(fetched_at: nil) }

  # Marks a month as queued, so the scheduler doesn't queue it again while it is in flight.
  def self.claim(deputy, year, month)
    upsert({ deputy_id: deputy.id, year: year, month: month, requested_at: Time.current },
           unique_by: %i[deputy_id year month], update_only: :requested_at)
  end
end
