# DEVELOPMENT ONLY: sign in as one of the sample users. This directory is loaded, and the route drawn, only in
# development (config/environments/development.rb and config/routes.rb).
class DevSessionsController < ApplicationController
  def create
    sign_in(User.samples.find(params[:user_id]))
    redirect_to account_path, status: :see_other
  end
end
