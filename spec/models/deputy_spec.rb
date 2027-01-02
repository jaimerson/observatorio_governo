require "rails_helper"

RSpec.describe Deputy do
  let!(:party) { create(:party) }

  describe ".needing_details" do
    it "includes deputies never fetched or fetched over a week ago" do
      never = create(:deputy)
      stale = create(:deputy, details_fetched_at: 8.days.ago)
      create(:deputy, details_fetched_at: 1.day.ago)

      expect(described_class.needing_details).to contain_exactly(never, stale)
    end
  end

  it "builds a readable param" do
    deputy = create(:deputy, name: "Isnaldo Bulhões Jr.")
    expect(deputy.to_param).to eq("#{deputy.id}-isnaldo-bulhoes-jr")
    expect(described_class.find(deputy.to_param)).to eq(deputy)
  end

  it "knows when it leads a party" do
    deputy = create(:deputy)
    expect(deputy).not_to be_leader

    party.update!(leader: deputy)
    expect(deputy.reload).to be_leader
  end

  describe ".random_photo_urls" do
    let!(:legislature) { create(:legislature, starts_on: 1.year.ago.to_date, ends_on: 1.year.from_now.to_date) }

    it "returns up to N photo URLs of deputies that have one, in random order" do
      create_list(:deputy, 5, legislature: legislature, photo_url: "https://x.test/p.jpg")
      create(:deputy, legislature: legislature, photo_url: nil)
      create(:deputy, legislature: legislature, photo_url: "")

      urls = described_class.random_photo_urls(3)

      expect(urls).to eq([ "https://x.test/p.jpg" ] * 3)
      expect(described_class.random_photo_urls(50).size).to eq(5)
    end

    it "skips anything that isn't http(s), even if it got into the database" do
      create(:deputy, legislature: legislature, photo_url: "https://x.test/ok.jpg")
      create(:deputy, legislature: legislature).update_columns(photo_url: "javascript:alert(1)")

      expect(described_class.random_photo_urls(10)).to eq([ "https://x.test/ok.jpg" ])
    end

    it "leaves out old legislatures and photos known to be missing" do
      old = create(:legislature, starts_on: 9.years.ago.to_date, ends_on: 5.years.ago.to_date)
      create(:deputy, legislature: old)
      create(:deputy, legislature: legislature, photo_available: false)
      shown = create(:deputy, legislature: legislature, photo_available: true)

      expect(described_class.random_photo_urls(10)).to eq([ shown.photo_url ])
    end
  end

  it "rejects unknown kinds" do
    expect { build(:deputy, kind: "senator") }.to raise_error(ArgumentError)
  end
end
