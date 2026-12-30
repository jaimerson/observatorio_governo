# /conta: the signed-in person's devices.
class AccountViewModel
  def initialize(user, current_session)
    @user = user
    @current_session = current_session
  end

  # This device first, then the newest.
  def sessions
    @sessions ||= @user.user_sessions.live.order(created_at: :desc).to_a.partition { |s| current?(s) }.flatten
  end

  def current?(session) = session.id == @current_session.id

  def other_sessions? = sessions.any? { |s| !current?(s) }
end
