require "rails_helper"

RSpec.describe ExpenseImporter do
  let(:deputy) { create(:deputy) }
  let(:last_page) { [ { "rel" => "self" } ] }
  let(:more) { [ { "rel" => "next" } ] }

  def item(document, glosa = 0.0) = { "valorDocumento" => document, "valorGlosa" => glosa, "valorLiquido" => -document, "cnpjCpfFornecedor" => "123" }

  it "sums document value minus glosa, ignoring valorLiquido, in exact cents" do
    month = described_class.page(deputy, 2026, 3, 1, "dados" => [ item(10.10), item(0.2, 0.1), item(-5.0) ], "links" => last_page)

    expect(month.total_cents).to eq(1010 + 10 - 500)
    expect(month.items_count).to eq(3)
    expect(month.fetched_at).to be_present
  end

  it "is not complete until the last page arrives, and repeating a page doesn't double count" do
    2.times { described_class.page(deputy, 2026, 3, 1, "dados" => [ item(100.0) ], "links" => more) }
    month = ExpenseMonth.find_by!(deputy: deputy, year: 2026, month: 3)
    expect([ month.total_cents, month.fetched_at ]).to eq([ 10_000, nil ])

    described_class.page(deputy, 2026, 3, 2, "dados" => [ item(50.0) ], "links" => last_page)
    expect(month.reload).to have_attributes(total_cents: 15_000, items_count: 2)
    expect(month.fetched_at).to be_present
  end

  it "drops pages beyond the last one when a month shrinks" do
    described_class.page(deputy, 2026, 3, 1, "dados" => [ item(100.0) ], "links" => more)
    described_class.page(deputy, 2026, 3, 2, "dados" => [ item(50.0) ], "links" => last_page)
    described_class.page(deputy, 2026, 3, 1, "dados" => [ item(100.0) ], "links" => last_page)

    expect(ExpenseMonth.find_by!(deputy: deputy, year: 2026, month: 3).total_cents).to eq(10_000)
  end

  it "records an empty month as fetched" do
    month = described_class.page(deputy, 2026, 4, 1, "dados" => [], "links" => last_page)
    expect([ month.total_cents, month.fetched_at.present? ]).to eq([ 0, true ])
  end

  it "stores nothing about suppliers" do
    described_class.page(deputy, 2026, 3, 1, "dados" => [ item(10.0) ], "links" => last_page)
    expect(ExpenseMonth.column_names.grep(/cnpj|cpf|supplier|fornecedor/i)).to be_empty
  end
end
