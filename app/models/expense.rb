# One line of a deputy's quota spending (a document the Câmara published), see ExpenseImporter.
class Expense < ApplicationRecord
  belongs_to :expense_month

  # What counts: the document's value minus what the Câmara disallowed.
  def amount_cents = document_cents - disallowed_cents
end
