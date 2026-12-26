# /conta: what we store about the signed-in person, the follows consent, signing out and deleting the account.
class AccountsController < ApplicationController
  before_action :private_page
  before_action :require_user

  def show
    # Alphabetical by the name shown, ignoring case and accents.
    @follows = current_user.follows.includes(:deputy, :party, :state).to_a.sort_by do |follow|
      I18n.transliterate(follow.party ? follow.party.identifier : follow.target.name).downcase
    end
  end

  def consent
    params[:follows_consent] == "1" ? current_user.give_follows_consent! : current_user.withdraw_follows_consent!
    redirect_to account_path, status: :see_other
  end

  def sign_out_session
    sign_out
    redirect_to root_path, status: :see_other
  end

  # LGPD right of erasure: the row goes.
  def destroy
    current_user.destroy!
    forget_login
    redirect_to login_path(excluida: 1), status: :see_other
  end
end
