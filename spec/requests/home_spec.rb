require "rails_helper"

RSpec.describe "Home", type: :request do
  it "shows the hero, the search box and a link to all deputies, without a results grid" do
    create_list(:deputy, 5)

    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Conheça seus deputados", 'role="combobox"', 'action="/deputados"')
    expect(response.body).to include(%(href="#{deputies_path}"))
    expect(response.body).not_to include("deputados encontrados")
    expect(response.body).not_to include("Deputado Teste") # no names listed, only decorative photos
  end

  it "draws deputies' photos in a decorative SVG behind the title" do
    deputies = create_list(:deputy, 12)

    get root_path

    expect(response.body).to include('role="presentation"')
    expect(response.body.scan("<image ").size).to be_between(1, 12)
    deputies.each { |d| expect(response.body.scan(d.photo_url).size).to be <= 1 }
    expect(response.body).to match(/aria-hidden="true"/)
  end

  it "marks each photo for the animation, starting from the server-rendered position" do
    create_list(:deputy, 12)

    get root_path

    expect(response.body).to include('data-controller="photo-cloud"')
    bubbles = response.body.scan(/<g transform="translate\(([\d.]+) ([\d.]+)\)"\s+data-photo-cloud-target="bubble" data-x="([\d.]+)" data-y="([\d.]+)" data-r="(\d+)"/)
    expect(bubbles.size).to eq(response.body.scan("<image ").size)
    expect(bubbles).to all(satisfy { |tx, ty, x, y, r| tx == x && ty == y && r.to_i.positive? })
  end

  it "shows a different cloud on each refresh" do
    create_list(:deputy, 80)

    clouds = 3.times.map do
      get root_path
      response.body.scan(%r{href="(https://[^"]+\.jpg)"}).flatten.sort
    end

    expect(clouds.uniq.size).to be > 1
  end

  it "still renders with no deputies" do
    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Conheça seus deputados")
    expect(response.body).not_to include("<image ")
  end

  it "never puts an unsafe photo URL in the page" do
    create(:deputy, photo_url: "javascript:alert(1)")

    get root_path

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
