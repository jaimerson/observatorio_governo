require "rails_helper"

# The Câmara answers 404 for many older deputies' photos, which only the browser finds out.
RSpec.describe "Deputy photos", type: :system do
  it "swaps a photo that fails to load for the person icon" do
    deputy = create(:deputy, photo_url: "/missing-photo.jpg")

    visit deputy_path(deputy)

    expect(page).to have_css("main img[src*='/assets/person-']")
    expect(page).to have_no_css("img[src='/missing-photo.jpg']")
  end
end
