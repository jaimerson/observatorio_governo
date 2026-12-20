# One deputy's quota spending in one month (see ExpenseImporter). Amounts are in cents of Real.
class ExpenseMonth < ApplicationRecord
  belongs_to :deputy
  has_many :expenses, dependent: :delete_all

  validates :year, :month, presence: true

  scope :fetched, -> { where.not(fetched_at: nil) }
  scope :newest_first, -> { order(year: :desc, month: :desc) }

  def first_day = Date.new(year, month, 1)

  # Marks a month as queued, so the scheduler doesn't queue it again while it is in flight.
  def self.claim(deputy, year, month)
    upsert({ deputy_id: deputy.id, year: year, month: month, requested_at: Time.current },
           unique_by: %i[deputy_id year month], update_only: :requested_at)
  end
end
