# Who is responsible for personal data on this site (the LGPD's "controlador") and how
# to reach them. Shown on the privacy and cookie policy pages.
#
#   LGPD_CONTROLLER_NAME   name of the person or organization running the site
#   LGPD_CONTACT_EMAIL     where people send requests about their data
#   LGPD_DPO_NAME          optional: the data protection officer ("encarregado"), if any
#
# Required in production, so a placeholder can never go live. (Image builds run with
# SECRET_KEY_BASE_DUMMY and don't need them.)
settings = {
  controller_name: ENV["LGPD_CONTROLLER_NAME"].presence,
  contact_email: ENV["LGPD_CONTACT_EMAIL"].presence,
  dpo_name: ENV["LGPD_DPO_NAME"].presence
}

if Rails.env.production? && ENV["SECRET_KEY_BASE_DUMMY"].blank?
  missing = { "LGPD_CONTROLLER_NAME" => :controller_name, "LGPD_CONTACT_EMAIL" => :contact_email }.reject { |_, key|
 settings[key] }.keys
  raise "Set #{missing.join(' and ')}: the privacy and cookie policies must name who runs the site" if missing.any?
elsif !Rails.env.production?
  settings[:controller_name] ||= "Example Controller (development)"
  settings[:contact_email] ||= "privacy@example.com"
end

Rails.application.config.x.lgpd = ActiveSupport::OrderedOptions.new.merge!(settings)
