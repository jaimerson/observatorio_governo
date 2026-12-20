# Sums one page of GET /deputados/{id}/despesas (one deputy, one month) into an ExpenseMonth.
#
# The amount of an item is valorDocumento - valorGlosa (the document's value minus what was
# disallowed). valorLiquido is not used: in the data the API serves it is the document's value
# with the sign flipped. Nothing about suppliers or documents is stored.
class ExpenseImporter
  # Idempotent: a page is stored under its number, so repeating it doesn't double count. When
  # the last page arrives the month is marked fetched and pages beyond it (left from an
  # earlier, longer fetch) are dropped. Returns the ExpenseMonth.
  def self.page(deputy, year, month, page, body)
    items = body.fetch("dados")
    last = !Camara::Client.next_page?(body)

    ExpenseMonth.transaction do
      expense_month = ExpenseMonth.lock.create_or_find_by!(deputy: deputy, year: year, month: month)
      pages = expense_month.pages.merge(page.to_s => { "cents" => items.sum { |item| cents(item) }, "items" => items.size })
      pages = pages.select { |number, _| number.to_i <= page } if last

      attributes = {
        pages: pages,
        total_cents: pages.values.sum { |entry| entry["cents"] },
        items_count: pages.values.sum { |entry| entry["items"] }
      }
      attributes[:fetched_at] = Time.current if last
      expense_month.update!(attributes)
      expense_month
    end
  end

  # Cents of Real, from the API's decimal numbers (exact, no float rounding).
  def self.cents(item)
    ((BigDecimal(item["valorDocumento"].to_s) - BigDecimal(item["valorGlosa"].to_s)) * 100).round.to_i
  end
end
