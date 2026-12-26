# /entrar: the sign-in page (which also creates the account, the first time).
class LoginsController < ApplicationController
  before_action :private_page

  def new
    back = url_from(params[:volta]) # only our own pages: nil for anything pointing elsewhere
    return redirect_to back || account_path if current_user

    session[:return_to] = back if back

    @sample_users = User.samples if AuthSettings.dev_selector?
  end
end
