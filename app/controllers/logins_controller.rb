# /entrar: the sign-in page (which also creates the account, the first time).
class LoginsController < ApplicationController
  before_action :private_page

  def new
    return redirect_to account_path if current_user

    @sample_users = User.samples if AuthSettings.dev_selector?
  end
end
