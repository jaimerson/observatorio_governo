# /conta: what we store about the signed-in person, the follows consent, the signed-in devices, signing out and deleting
# the account.
class AccountsController < ApplicationController
  before_action :private_page
  before_action :require_user

  def show
    @view_model = AccountViewModel.new(current_user, current_session)
  end

  def consent
    params[:follows_consent] == "1" ? current_user.give_follows_consent! : current_user.withdraw_follows_consent!
    redirect_to account_path, status: :see_other
  end

  def sign_out_session
    sign_out
    redirect_to root_path, status: :see_other
  end

  # One device from the list; only one's own can be found.
  def sign_out_device
    device = current_user.user_sessions.find(params[:id])
    return sign_out_session if device == current_session

    device.destroy!
    redirect_to account_path, status: :see_other
  end

  def sign_out_other_devices
    current_user.user_sessions.where.not(id: current_session.id).delete_all
    redirect_to account_path, status: :see_other
  end

  # LGPD right of erasure: the row goes.
  def destroy
    current_user.destroy!
    forget_login
    redirect_to login_path(excluida: 1), status: :see_other
  end
end
