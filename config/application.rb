require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
require "action_mailbox/engine"
require "action_text/engine"
require "action_view/railtie"
require "action_cable/engine"
# require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module ObservatorioGoverno
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks generators])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.

    # Failed requests render ErrorsController (in the site layout) instead of static files.
    config.exceptions_app = routes

    config.time_zone = "Brasilia"

    # The UI is in Brazilian Portuguese by default; every user-facing string lives
    # in config/locales (pt-BR.yml and en.yml, kept in sync by a spec).
    config.i18n.available_locales = %i[pt-BR en]
    config.i18n.default_locale = :"pt-BR"
    config.i18n.fallbacks = [ :"pt-BR" ]
    # app/lib/clients holds API clients namespaced by service (Camara::Client lives
    # in app/lib/clients/camara/client.rb), so it is its own autoload root.
    config.autoload_paths << Rails.root.join("app/lib/clients")
    config.eager_load_paths << Rails.root.join("app/lib/clients")
    # Nothing here uses Active Storage variants; image_processing 2.x no longer ships
    # a vips/mini_magick backend, so disable the processor instead of warning on boot.
    config.active_storage.variant_processor = :disabled

    # config.eager_load_paths << Rails.root.join("extras")

    # Don't generate system test files.
    config.generators.system_tests = nil

    # The mailer's log would carry addresses and, at debug level, the whole mail with its code.
    config.action_mailer.logger = nil

    # Background jobs run on Sidekiq (backed by Redis, see REDIS_URL).
    # The test environment overrides this with the :test adapter.
    config.active_job.queue_adapter = :sidekiq

    # Use RSpec + factory_bot in generators.
    config.generators do |g|
      g.test_framework :rspec
      g.fixture_replacement :factory_bot, dir: "spec/factories"
    end
  end
end
