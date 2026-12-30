# Stores one page of GET /deputados/{id}/despesas (one deputy, one month) as Expense lines and
# keeps the ExpenseMonth's totals up to date.
#
# An item's amount is valorDocumento - valorGlosa (the document's value minus what was
# disallowed). valorLiquido is not used: in the data the API serves it is the document's value
# with the sign flipped. Supplier names and CNPJ/CPF numbers are kept (both are published with each
# document). The number can identify a private person: it is stored but never rendered, indexed or logged.
class ExpenseImporter
  # Idempotent: the lines have no id of their own, so a page of a month is replaced as a whole.
  # The month is marked fetched when its last page arrives, and pages beyond it (left from an
  # earlier, longer fetch) are dropped. Returns the ExpenseMonth.
  def self.page(deputy, year, month, page, body)
    items = body.fetch("dados")
    last = !Camara::Client.next_page?(body)

    ExpenseMonth.transaction do
      expense_month = ExpenseMonth.lock.create_or_find_by!(deputy: deputy, year: year, month: month)
      expense_month.expenses.where(page: page).delete_all
      expense_month.expenses.where("page > ?", page).delete_all if last
      rows = items.map { |item| attributes_from_api(item).merge(expense_month_id: expense_month.id, page: page) }
      Expense.insert_all(rows) if rows.any?

      total, count = expense_month.expenses.pick(Arel.sql("COALESCE(SUM(document_cents - disallowed_cents), 0)"),
                                                 Arel.sql("COUNT(*)"))
      attributes = { total_cents: total, items_count: count }
      attributes.merge!(fetched_at: Time.current, failed_at: nil, failures: 0) if last
      expense_month.update!(attributes)
      expense_month
    end
  end

  # Maps one item of the API response to our columns.
  def self.attributes_from_api(item)
    {
      kind: item["tipoDespesa"],
      supplier_name: item["nomeFornecedor"],
      supplier_tax_id: item["cnpjCpfFornecedor"].to_s.gsub(/\D/, "").presence,
      issued_on: parse_date(item["dataDocumento"]),
      document_cents: cents(item["valorDocumento"]),
      disallowed_cents: cents(item["valorGlosa"]),
      document_url: HttpUrl.sanitize(item["urlDocumento"])
    }
  end

  # Cents of Real, from the API's decimal numbers (exact, no float rounding).
  def self.cents(value) = (BigDecimal(value.to_s.presence || "0") * 100).round.to_i

  def self.parse_date(value)
    Date.iso8601(value.to_s[0, 10])
  rescue Date::Error
    nil
  end
  private_class_method :parse_date
end
