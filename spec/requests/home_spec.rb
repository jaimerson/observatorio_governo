require "rails_helper"

RSpec.describe "Home", type: :request do
  let(:legislature) { create(:legislature, starts_on: 1.year.ago.to_date, ends_on: 1.year.from_now.to_date) }

  it "shows the hero, the search box and a link to all deputies, without a results grid" do
    create_list(:deputy, 5)

    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Conheça seus deputados", 'role="combobox"', 'action="/deputados"')
    expect(response.body).to include(%(href="#{deputies_path}"))
    expect(response.body).not_to include("deputados encontrados")
    expect(response.body).not_to include("Deputado Teste") # no names listed, only decorative photos
  end

  def photo_urls
    JSON.parse(CGI.unescapeHTML(response.body[/data-photo-cloud-photos-value="([^"]*)"/, 1]))
  end

  it "hands the photo URLs to the cloud controller, which draws them behind the title" do
    deputies = create_list(:deputy, 50, legislature: legislature)

    get root_path

    expect(response.body).to include('data-controller="photo-cloud"', 'role="presentation"', 'viewBox="0 0 1200 560"')
    expect(photo_urls.size).to eq(36)
    expect(photo_urls.uniq.size).to eq(36)
    expect(photo_urls - deputies.map(&:photo_url)).to be_empty
    expect(response.body).to match(/aria-hidden="true"/)
    expect(response.body).not_to include("<image ") # layout and drawing are the frontend's job
  end

  it "shows a different set of photos on each refresh" do
    create_list(:deputy, 80, legislature: legislature)

    sets = 3.times.map do
      get root_path
      photo_urls.sort
    end

    expect(sets.uniq.size).to be > 1
  end

  it "still renders with no deputies" do
    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Conheça seus deputados")
    expect(photo_urls).to eq([])
  end

  it "never puts an unsafe photo URL in the page" do
    create(:deputy, legislature: legislature, photo_url: "javascript:alert(1)")

    get root_path

    expect(photo_urls).to eq([])
    expect(response.body).not_to include("javascript:")
  end

  it "keeps the full list with filters on the deputies page" do
    allow(Deputy).to receive(:search).and_raise(Faraday::ConnectionFailed, "down")
    create(:deputy, name: "Maria Silva")

    get deputies_path

    expect(response.body).to include("Maria Silva", "Todos os estados", "1 deputado encontrado")
  end

  it "is in English with ?locale=en" do
    get root_path(locale: "en")

    expect(response.body).to include("Get to know your deputies", "Browse all deputies")
  end
end
