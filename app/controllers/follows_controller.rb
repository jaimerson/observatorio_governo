# The list of what the user follows, following and unfollowing. The first follow needs the user's consent to us storing
# what they follow.
class FollowsController < ApplicationController
  # The redirect leads to what was followed: keep "Redirected to ..." out of the logs.
  before_action { request.set_header("action_dispatch.redirect_filter", [ /./ ]) }
  before_action :private_page
  before_action :require_user
  before_action :find_target, except: :index

  def index
    @view_model = FollowingViewModel.new(current_user)
  end

  def create
    current_user.give_follows_consent! if params[:follows_consent] == "1"
    return render :consent, status: :unprocessable_content unless current_user.follows_consent?

    Follow.add(current_user, @target)
    redirect_to page_of_target, status: :see_other
  end

  def destroy
    Follow.remove(current_user, @target)
    redirect_back_or_to account_path, allow_other_host: false, status: :see_other
  end

  private

  def find_target
    model = Follow::TARGETS[params[:alvo].to_s] or return head :not_found
    @target = model.find(params[:alvo_id].to_i)
  end

  def page_of_target = polymorphic_path(@target)
end
