# Who is signed in. The only trace is the login cookie (encrypted, HttpOnly, SameSite=Lax), set when the visitor signs
# in and only then; a visitor without it costs no query. It holds the user's id and session token.
module Authentication
  extend ActiveSupport::Concern

  COOKIE = :login
  LIFETIME = 30.days

  included do
    helper_method :current_user
  end

  def current_user
    return @current_user if defined?(@current_user)

    id, token = cookies.encrypted[COOKIE]
    user = User.find_by(id: id) if id && token
    stored = user&.stored_token
    @current_user = (user if stored && ActiveSupport::SecurityUtils.secure_compare(stored, token.to_s))
  end

  private

  # Returns where to go next: the page of ours the visitor came from to sign in, or their account.
  def sign_in(user)
    back = url_from(session[:return_to])
    reset_session # a new session id for a signed-in browser
    cookies.encrypted[COOKIE] = { value: [ user.id, user.session_token ], expires: LIFETIME.from_now, httponly: true,
                                  same_site: :lax, secure: Rails.env.production? }
    @current_user = user
    back || account_path
  end

  def sign_out
    current_user&.reset_session_token!
    forget_login
  end

  def forget_login
    cookies.delete(COOKIE)
    reset_session
    @current_user = nil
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
