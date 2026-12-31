# DEVELOPMENT ONLY: sign in as one of the sample users. This directory is loaded, and the route drawn, only in
# development (config/environments/development.rb and config/routes.rb).
class DevSessionsController < ApplicationController
  def create
    redirect_to sign_in(User.samples.find(params[:user_id])), status: :see_other
  end
end
