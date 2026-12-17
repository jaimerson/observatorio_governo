require "vcr"
require "webmock/rspec"

VCR.configure do |config|
  config.cassette_library_dir = Rails.root.join("spec/fixtures/vcr_cassettes").to_s
  config.hook_into :webmock
  config.configure_rspec_metadata! # tag examples with `:vcr` to use a cassette
  config.ignore_localhost = true
  config.default_cassette_options = { record: :once }
end
