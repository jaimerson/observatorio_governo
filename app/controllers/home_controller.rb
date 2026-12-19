class HomeController < ApplicationController
  def show
    @photo_urls = Deputy.random_photo_urls(36)
  end
end
