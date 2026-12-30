# The Rails session is used ONLY on the sign-in and account pages (form protection, the Google round trip and the
# address a code was sent to), so its cookie appears only for someone signing in. Public pages must never touch it.
Rails.application.config.session_store :cookie_store, key: "signin", same_site: :lax, secure: Rails.env.production?,
                                                      httponly: true
