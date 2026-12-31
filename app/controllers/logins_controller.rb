# /entrar: the sign-in page (which also creates the account, the first time).
class LoginsController < ApplicationController
  RETURN_TO_BYTES = 512

  before_action :private_page

  def new
    back = url_from(params[:volta]) # only our own pages: nil for anything pointing elsewhere
    return redirect_to back || root_path if current_user

    # The session is a cookie: a very long address would not fit in it (and raise).
    session[:return_to] = back if back && back.bytesize <= RETURN_TO_BYTES

    @sample_users = User.samples if AuthSettings.dev_selector?
  end
end
