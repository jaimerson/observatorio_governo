# /entrar: the sign-in and sign-up page, and the e-mailed code. Every answer is the same whether or not an account
# exists for the address.
class LoginsController < ApplicationController
  before_action :private_page
  before_action :require_email_sign_in, only: %i[create code confirm]

  STORE = Rails.application.config.x.rate_limit_store
  TOO_MANY = -> { redirect_to login_path(erro: "muitas"), status: :see_other }
  BY_ADDRESS = -> { LoginCode.digest(params[:email].to_s.strip.downcase) }

  # Requests for a code: per visitor and per address.
  rate_limit to: 10, within: 1.hour, only: :create, name: "codes-ip", store: STORE, with: TOO_MANY
  rate_limit to: 5, within: 1.hour, only: :create, name: "codes-address", by: BY_ADDRESS, store: STORE, with: TOO_MANY
  # Tries at a code: per visitor and per pending address (each code also allows only 5).
  rate_limit to: 30, within: 1.hour, only: :confirm, name: "tries-ip", store: STORE, with: TOO_MANY
  rate_limit to: 20, within: 1.hour, only: :confirm, name: "tries-address",
             by: -> { LoginCode.digest(session[:login_email]) }, store: STORE, with: TOO_MANY

  def new
    redirect_to account_path if current_user
    @sample_users = User.samples if AuthSettings.dev_selector?
  end

  # Takes the address (and, to sign up, the name and the consent box) and sends a code.
  def create
    email = params[:email].to_s.strip.downcase
    name = params[:full_name].to_s.squish
    signing_up = params[:signup].present?
    unless email.length <= 254 && email.match?(URI::MailTo::EMAIL_REGEXP) && (!signing_up || name.present?)
      return redirect_to login_path(erro: "dados"), status: :see_other
    end

    pending = LoginCode.start(email, name: (name if signing_up),
                                     follows_consent: signing_up && params[:follows_consent] == "1")
    session[:login_email] = email
    SendLoginCodeJob.perform_later(pending.id, I18n.locale.to_s)
    redirect_to login_code_path, status: :see_other
  end

  def code
    redirect_to login_path unless session[:login_email]
  end

  def confirm
    pending = session[:login_email] && LoginCode.redeem(session[:login_email], params[:code].to_s.strip)
    user = pending && AccountSignIn.from_code(pending)
    return redirect_to login_code_path(erro: "codigo"), status: :see_other unless user

    sign_in(user)
    redirect_to account_path, status: :see_other
  end

  private

  def require_email_sign_in
    head :not_found unless AuthSettings.email?
  end
end
