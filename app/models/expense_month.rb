# One deputy's quota spending in one month (see ExpenseImporter). Amounts are in cents of Real.
class ExpenseMonth < ApplicationRecord
  # A month that failed this often is not asked for again for a former deputy (nor holds up their turn).
  GIVE_UP_AFTER = 3

  belongs_to :deputy
  has_many :expenses, dependent: :delete_all

  validates :year, :month, presence: true

  scope :fetched, -> { where.not(fetched_at: nil) }
  scope :newest_first, -> { order(year: :desc, month: :desc) }

  def first_day = Date.new(year, month, 1)
end
