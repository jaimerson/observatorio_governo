# Browser features the site never uses are switched off. Rails' own permissions_policy
# DSL still sends the obsolete Feature-Policy header, so the current header is set directly.
Rails.application.config.action_dispatch.default_headers["Permissions-Policy"] =
  %w[camera microphone geolocation payment usb gyroscope accelerometer].map { |feature| "#{feature}=()" }.join(", ")
