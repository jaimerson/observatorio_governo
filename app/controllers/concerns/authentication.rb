# Who is signed in. The only trace is the login cookie (encrypted, HttpOnly, SameSite=Lax), set when the visitor signs
# in and only then; a visitor without it costs no query. It holds the id and token of this device's UserSession.
module Authentication
  extend ActiveSupport::Concern

  COOKIE = :login

  included do
    helper_method :current_user
  end

  def current_user = current_session&.user

  def current_session
    return @current_session if defined?(@current_session)

    id, token = cookies.encrypted[COOKIE]
    found = UserSession.live.eager_load(:user).find_by(id: id) if id && token
    @current_session = (found if found&.matches?(token))
  end

  private

  # Returns where to go next: the page of ours the visitor came from to sign in, or the home page (their feed).
  def sign_in(user)
    back = url_from(session[:return_to])
    UserSession.expired.delete_all
    current_session&.destroy! # signing in again on this device replaces its session
    reset_session # a new session id for a signed-in browser
    @current_session, token = UserSession.start!(user, user_agent: request.user_agent)
    cookies.encrypted[COOKIE] = { value: [ @current_session.id, token ], expires: @current_session.expires_at,
                                  httponly: true, same_site: :lax, secure: Rails.env.production? }
    back || root_path
  end

  # This device only.
  def sign_out
    current_session&.destroy!
    forget_login
  end

  def forget_login
    cookies.delete(COOKIE)
    reset_session
    @current_session = nil
  end

  def require_user
    redirect_to login_path, status: :see_other unless current_user
  end

  # Whether the signed-in person follows this; a page that shows it is theirs alone.
  def followed?(target)
    return false unless current_user

    private_page
    Follow.where(user_id: current_user.id, **Follow.key(target)).exists?
  end

  # Pages about one person must not be kept by any cache.
  def private_page
    response.cache_control.replace(private: true, extras: [ "no-store" ])
  end
end
