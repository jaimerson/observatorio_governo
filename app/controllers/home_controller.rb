class HomeController < ApplicationController
  def show
    @cloud = PhotoCloud.random
  end
end
