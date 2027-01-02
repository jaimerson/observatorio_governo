# Further pages of the signed-in feed (the first one is the home page).
class FeedController < ApplicationController
  before_action :private_page
  before_action :require_user

  def show
    @view_model = FeedViewModel.new(current_user, params.slice(:aba, :uf, :fonte, :antes))
  end
end
