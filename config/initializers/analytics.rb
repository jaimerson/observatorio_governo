# Google Analytics (GA4), only for visitors who accept it (docs/analytics.md). Off unless GA_MEASUREMENT_ID is set.
#
#   GA_MEASUREMENT_ID   the web data stream's id, "G-XXXXXXXXXX". Not a secret: it is in the pages.
id = ENV["GA_MEASUREMENT_ID"].to_s.strip
valid = id.match?(/\AG-[A-Z0-9]+\z/)
Rails.logger&.warn("GA_MEASUREMENT_ID is not a GA4 measurement id: analytics stays off") if id.present? && !valid

Rails.application.config.x.analytics = ActiveSupport::OrderedOptions.new.merge!(measurement_id: (id if valid))
