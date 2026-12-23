# Browser specs (`type: :system`, JavaScript on) run in headless Chromium through Cuprite (Chrome DevTools
# Protocol, no chromedriver). They are slower than request specs: use them for behaviour that only exists in
# the browser (Stimulus controllers, focus, clicks), not for what a request spec can check.
# Needs Chromium (in the devcontainer and on CI's ubuntu runners) and the built CSS (`bin/rails tailwindcss:build`).
require "capybara/rspec"
require "capybara/cuprite"

# Options for Rails' own `driven_by(:cuprite, ...)` registration (it replaces any driver we register ourselves).
CUPRITE_OPTIONS = {
  # Needed inside a container without user namespaces (devcontainer, CI): Chromium's sandbox cannot start there.
  browser_options: { "no-sandbox" => nil },
  process_timeout: 20,
  js_errors: true
}.tap do |options|
  options[:browser_path] = ENV["BROWSER_PATH"] if ENV["BROWSER_PATH"].present? # else Ferrum finds chrome/chromium
end

Capybara.default_driver = :rack_test
Capybara.default_max_wait_time = 5
Capybara.server = :puma, { Silent: true }

RSpec.configure do |config|
  config.before(:each, type: :system) { driven_by(:cuprite, screen_size: [ 1280, 900 ], options: CUPRITE_OPTIONS) }
end
