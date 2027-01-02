# Content Security Policy: only our own scripts and styles run. Inline scripts and styles
# (the importmap, Turbo's progress bar) are allowed only with the per-request nonce.
# Photos come from the Câmara, news pictures from the outlets that allow it (img-src). The Google hosts are for
# Analytics, which is only loaded for visitors who accept it (docs/analytics.md). Set CSP_REPORT_ONLY=1 to
# log violations
# in the browser console without blocking, e.g. while testing a change.
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :none
    policy.base_uri    :self
    # Signing in with Google posts to us, which redirects there.
    policy.form_action :self, "https://accounts.google.com"
    policy.frame_ancestors :none
    policy.object_src  :none
    policy.script_src  :self, "https://www.googletagmanager.com"
    policy.style_src   :self
    policy.img_src     :self, :data, "https://www.camara.leg.br",
                       "https://imagens.ebc.com.br", "https://www12.senado.leg.br", # news pictures
                       "https://*.google-analytics.com", "https://www.googletagmanager.com"
    policy.font_src    :self
    policy.connect_src :self, "https://*.google-analytics.com", "https://*.analytics.google.com",
                       "https://www.googletagmanager.com"
    policy.manifest_src :self
    policy.worker_src :self
  end

  # No session in this app (it would set a cookie), so the nonce is random per request.
  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src style-src]

  config.content_security_policy_report_only = ENV["CSP_REPORT_ONLY"].present?
end
