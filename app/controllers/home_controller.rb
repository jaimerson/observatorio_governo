class HomeController < ApplicationController
  # The landing page; signed in, the feed.
  def show
    if current_user
      private_page
      @feed = FeedViewModel.new(current_user, params.slice(:aba, :uf, :fonte))
      return
    end

    @photo_urls = Deputy.random_photo_urls(36)
  end
end
