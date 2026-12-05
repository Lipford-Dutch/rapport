require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

# Loaded before boot: database.yml, storage.yml and bin/rapport use them.
require_relative "../lib/rapport/version"
require_relative "../lib/rapport/data_dir"
require_relative "../lib/rapport/server_lock"
require_relative "../lib/rapport/settings"

module Rapport
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks rapport/version.rb rapport/data_dir.rb rapport/server_lock.rb rapport/settings.rb rapport/cli.rb rapport/cli])

    server do
      Rapport::ServerLock.acquire!
    end

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # "Today" for due dates and Overdue follows RAPPORT_TIME_ZONE (or TZ);
    # database timestamps stay UTC.
    begin
      config.time_zone = Rapport::Settings.time_zone
    rescue Rapport::Settings::Error => e
      abort "rapport: #{e.message}"
    end
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
