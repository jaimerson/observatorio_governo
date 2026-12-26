# Where Google sends the visitor back (see config/initializers/omniauth.rb, which starts the trip).
class GoogleSessionsController < ApplicationController
  before_action :private_page

  def create
    auth = request.env["omniauth.auth"]
    consent = session.delete(:follows_consent) == true
    user = auth && AccountSignIn.from_google(auth, follows_consent: consent)
    return failure unless user

    sign_in(user)
    redirect_to account_path, status: :see_other
  end

  def failure
    redirect_to login_path(erro: "google"), status: :see_other
  end
end
