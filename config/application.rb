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
require_relative "../lib/rapport/money"

module Rapport
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks puma rapport/version.rb rapport/data_dir.rb rapport/server_lock.rb rapport/settings.rb rapport/money.rb rapport/cli.rb rapport/cli rapport/link/schemas])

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
      config.x.rapport_url = Rapport::Settings.url
      config.time_zone = Rapport::Settings.time_zone
    rescue Rapport::Settings::Error => e
      abort "rapport: #{e.message}"
    end
    # Uploads are served only through the app's own signed-in routes
    # (RecordPicturesController, RecordFilesController), never through
    # Active Storage's public blob URLs.
    config.active_storage.draw_routes = false
    # A backup holds the original uploads, not their resized copies; without
    # variant records a resized copy missing after a restore is made again.
    config.active_storage.track_variants = false
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
