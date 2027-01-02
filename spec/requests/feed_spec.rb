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

  def article(title, at)
    NewsArticle.create!(source_key: "agencia-camara", url: "https://example.org/#{title.parameterize}", title: title,
                        published_at: at)
  end

  it "takes turns between events and news, however much fresher the news is" do
    3.times { |n| expense(followed, "Posto #{n};", 10) }
    25.times { |n| article("Manchete #{n};", n.minutes.ago) }
    FeedBuilder.call
    sign_in

    get root_path

    kinds = response.body.scan(/Posto \d;|Manchete \d+;/).map { |text| text.split.first }
    expect(kinds.first(6)).to eq(%w[Posto Manchete] * 3)
    expect(kinds.size).to eq(20)

    get feed_path(aba: "todos", antes: CGI.unescape(response.body[/antes=([^"&]+)/, 1]))
    expect(response.body.scan(/Manchete \d+;/).size).to eq(8)
    expect(response.body).not_to include("Posto")
  end

  it "shows all the news in the following tab, with only the followed deputies' events" do
    expense(followed, "Posto Um", 3)
    expense(other, "Posto Dois", 2)
    article("Manchete do dia", 1.hour.ago)
    FeedBuilder.call
    sign_in
    post follow_path, params: { alvo: "deputado", alvo_id: followed.id }

    get root_path

    expect(response.body).to include("Posto Um", "Manchete do dia", deputy_path(followed))
    expect(response.body).not_to include("Posto Dois")
  end

  it "narrows the all tab to a state, leaving out the news, and keeps the filter across pages" do
    pe = create(:state, abbreviation: "PE", name: "Pernambuco")
    sp = create(:state, abbreviation: "SP", name: "São Paulo")
    21.times { |n| expense(followed.tap { |d| d.update!(state: pe) }, "Recife #{n};", 2) }
    expense(other.tap { |d| d.update!(state: sp) }, "Santos", 1)
    article("Manchete do dia", 1.hour.ago)
    FeedBuilder.call
    sign_in

    get root_path(uf: "pe")

    expect(response.body).to include("Recife")
    expect(response.body).not_to include("Santos", "Manchete")
    older = CGI.unescapeHTML(response.body[%r{href="(/novidades[^"]+)"}, 1])
    expect(older).to include("uf=PE")
    get older
    expect(response.body.scan(/Recife \d+;/).size).to eq(1)
    expect(response.body).not_to include("Santos")
  end

  it "shows no date or time on the cards" do
    expense(followed, "Posto", 2)
    article("Manchete", 1.day.ago)
    FeedBuilder.call
    sign_in

    get root_path

    expect(Nokogiri::HTML(response.body).css("article time")).to be_empty
  end

  it "narrows to one outlet from its name, keeping the filter across pages" do
    expense(followed, "Posto", 2)
    21.times { |n| article("Camara #{n};", n.minutes.ago) }
    article("Outra", 1.minute.ago).update!(source_key: "agencia-brasil")
    FeedBuilder.call
    sign_in

    get root_path
    expect(response.body).to include("?fonte=agencia-brasil")

    get root_path(fonte: "agencia-camara")
    expect(response.body.scan(/Camara \d+;/).size).to eq(20)
    expect(response.body).not_to include("Outra", "Posto")

    get CGI.unescapeHTML(response.body[%r{href="(/novidades[^"]+)"}, 1])
    expect(response.body.scan(/Camara \d+;/).size).to eq(1)
    expect(response.body).not_to include("Outra", "Posto")

    get root_path(fonte: "nobody")
    expect(response.body).to include("Outra", "Posto")
  end

  it "shows a news item's headline and excerpt, never its full text" do
    article("Manchete", 1.hour.ago).update!(description: "Um resumo do feed.", full_text: "O texto inteiro.")
    FeedBuilder.call
    sign_in

    get root_path

    expect(response.body).to include("Manchete", "Um resumo do feed.")
    expect(response.body).not_to include("O texto inteiro.")
  end

  it "says why each card is there, in the following tab only" do
    followed.update!(state: create(:state))
    expense(followed, "Posto Um", 3)
    article("Manchete", 1.hour.ago)
    FeedBuilder.call
    sign_in
    post follow_path, params: { alvo: "deputado", alvo_id: followed.id }
    post follow_path, params: { alvo: "estado", alvo_id: followed.state_id }

    get root_path
    tips = Nokogiri::HTML(response.body).css("[role=tooltip]").map(&:text)
    names = [ followed.name, followed.state.name ].sort.to_sentence(locale: :"pt-BR")
    expect(tips).to contain_exactly("Você segue #{names}.", I18n.t("feed.why.news"))

    get root_path(aba: "todos")
    expect(response.body).not_to include('role="tooltip"')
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
    FeedItem.update_all(occurred_at: 1.day.ago)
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
