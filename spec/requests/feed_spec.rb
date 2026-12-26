require "rails_helper"

RSpec.describe "The feed", type: :request do
  around do |example|
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "g-1", info: { name: "Ana", email: "ana@example.com", email_verified: true }
    )
    example.run
    OmniAuth.config.mock_auth.clear
    OmniAuth.config.test_mode = false
  end

  before { allow(AuthSettings).to receive(:google?).and_return(true) }

  def sign_in
    post "/auth/google_oauth2", params: { follows_consent: "1" }
    follow_redirect! while response.location.to_s.include?("/auth/")
  end

  def expense(deputy, supplier, days_ago)
    day = days_ago.days.ago.to_date
    month = deputy.expense_months.find_or_create_by!(year: day.year, month: day.month) { |m| m.fetched_at = Time.current }
    month.expenses.create!(page: 1, issued_on: day, document_cents: 50_000, supplier_name: supplier,
                           supplier_tax_id: "12345678000199")
  end

  let(:followed) { create(:deputy, name: "Maria Silva") }
  let(:other) { create(:deputy, name: "João Souza") }

  it "leaves the home page as it was for visitors" do
    get root_path

    expect(response.body).not_to include("Seguindo")
    get feed_path
    expect(response).to redirect_to(login_path)
  end

  it "shows everything while nothing is followed, and only what is followed once something is" do
    expense(followed, "Posto Um", 3)
    expense(other, "Posto Dois", 2)
    FeedBuilder.call
    sign_in

    get root_path
    expect(response.body).to include("Posto Um", "Posto Dois", "R$")
    expect(response.body).not_to include("12345678000199", "12.345.678")
    expect(response.body.index("Posto Dois")).to be < response.body.index("Posto Um")
    expect(response.headers["Cache-Control"]).to include("no-store")

    post follow_path, params: { alvo: "deputado", alvo_id: followed.id }
    get root_path
    expect(response.body).to include("Posto Um")
    expect(response.body).not_to include("Posto Dois")

    get root_path(aba: "todos")
    expect(response.body).to include("Posto Dois")
  end

  it "tags a deputy who is no longer in office" do
    expense(create(:deputy, name: "Ana Lima", situation: "Fim de Mandato"), "Posto", 1)
    FeedBuilder.call
    sign_in

    get root_path

    expect(response.body).to include("Ana Lima", I18n.t("deputies.status.term_ended"))
  end

  it "says what to do when the following tab is empty" do
    sign_in

    get root_path(aba: "seguindo")

    expect(response.body).to include("quando você seguir")
  end

  it "pages by the last item seen, without repeating or skipping, even at the same moment" do
    25.times { |n| expense(followed, "Fornecedor #{n.to_s.rjust(2, '0')};", 1) }
    FeedBuilder.call
    sign_in

    get root_path
    first = response.body.scan(/Fornecedor \d\d;/)
    cursor = CGI.unescape(response.body[/antes=([^"&]+)/, 1])
    get feed_path(aba: "todos", antes: cursor)
    second = response.body.scan(/Fornecedor \d\d;/)

    expect([ first.size, second.size, (first | second).size ]).to eq([ 20, 5, 25 ])
    expect(response.body).not_to include("Ver itens mais antigos") # the last page
  end

  it "costs the same number of queries however many items it shows" do
    count = lambda do
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get root_path }
      queries
    end
    expense(followed, "Um", 1)
    FeedBuilder.call
    sign_in
    one = count.call
    10.times { |n| expense(create(:deputy), "Mais #{n}", 2) }
    FeedBuilder.call

    expect(count.call).to eq(one)
  end

  it "ignores a cursor that means nothing" do
    sign_in

    [ "';--_x", "999999999-01-01T00:00:00Z_1", "2026-01-01T00:00:00Z_#{10**30}", [ "a" ] ].each do |cursor|
      get feed_path(antes: cursor)

      expect(response).to have_http_status(:ok), cursor.to_s
    end
  end
end
