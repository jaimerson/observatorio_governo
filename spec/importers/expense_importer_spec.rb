require "rails_helper"

RSpec.describe ExpenseImporter do
  let(:deputy) { create(:deputy) }
  let(:last_page) { [ { "rel" => "self" } ] }
  let(:more) { [ { "rel" => "next" } ] }

  def item(document, glosa = 0.0, **extra)
    { "valorDocumento" => document, "valorGlosa" => glosa, "valorLiquido" => -document, "tipoDespesa" => "TELEFONIA",
      "nomeFornecedor" => "OPERADORA SA", "cnpjCpfFornecedor" => "12345678000199", "dataDocumento" => "2026-03-04T00:00:00",
      "urlDocumento" => "https://www.camara.leg.br/doc/1.pdf" }.merge(extra)
  end

  def month = ExpenseMonth.find_by!(deputy: deputy, year: 2026, month: 3)

  it "stores each line and sums document value minus glosa, ignoring valorLiquido, in exact cents" do
    described_class.page(deputy, 2026, 3, 1, "dados" => [ item(10.10), item(0.2, 0.1), item(-5.0) ], "links" => last_page)

    expect(month).to have_attributes(total_cents: 1010 + 10 - 500, items_count: 3)
    expect(month.fetched_at).to be_present
    expect(month.expenses.order(:id).first).to have_attributes(
      kind: "TELEFONIA", supplier_name: "OPERADORA SA", issued_on: Date.new(2026, 3, 4), document_cents: 1010, disallowed_cents: 0,
      document_url: "https://www.camara.leg.br/doc/1.pdf", page: 1
    )
  end

  it "is not complete until the last page arrives, and repeating a page doesn't double count" do
    2.times { described_class.page(deputy, 2026, 3, 1, "dados" => [ item(100.0) ], "links" => more) }
    expect([ month.total_cents, month.fetched_at, month.expenses.count ]).to eq([ 10_000, nil, 1 ])

    described_class.page(deputy, 2026, 3, 2, "dados" => [ item(50.0) ], "links" => last_page)
    expect(month).to have_attributes(total_cents: 15_000, items_count: 2)
    expect(month.fetched_at).to be_present
  end

  it "drops pages beyond the last one when a month shrinks" do
    described_class.page(deputy, 2026, 3, 1, "dados" => [ item(100.0) ], "links" => more)
    described_class.page(deputy, 2026, 3, 2, "dados" => [ item(50.0) ], "links" => last_page)
    described_class.page(deputy, 2026, 3, 1, "dados" => [ item(100.0) ], "links" => last_page)

    expect([ month.total_cents, month.expenses.count ]).to eq([ 10_000, 1 ])
  end

  it "records an empty month as fetched" do
    described_class.page(deputy, 2026, 4, 1, "dados" => [], "links" => last_page)

    april = ExpenseMonth.find_by!(deputy: deputy, year: 2026, month: 4)
    expect([ april.total_cents, april.fetched_at.present? ]).to eq([ 0, true ])
  end

  it "keeps only http(s) document links and never the supplier's CNPJ/CPF" do
    described_class.page(deputy, 2026, 3, 1, "dados" => [ item(1.0, "urlDocumento" => "javascript:alert(1)") ], "links" => last_page)

    expect(month.expenses.first.document_url).to be_nil
    expect(Expense.column_names.grep(/cnpj|cpf/i)).to be_empty
  end
end
