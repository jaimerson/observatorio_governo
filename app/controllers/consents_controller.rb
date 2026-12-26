# Records the visitor's cookie choice (the banner and the cookie policy page post here).
class ConsentsController < ApplicationController
  # The only thing this does is set a harmless choice cookie. Skipping CSRF protection
  # keeps the site from needing a session (and its cookie) before anyone has chosen.
  skip_forgery_protection

  def create
    case params[:choice]
    when "accepted", "all" then cookie_consent.accept!(params[:choice])
    when "declined" then cookie_consent.decline!
    else return head :unprocessable_content
    end

    redirect_back_or_to root_path, allow_other_host: false, status: :see_other
  end
end
