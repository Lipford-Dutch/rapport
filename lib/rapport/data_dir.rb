require "pathname"

module Rapport
  # Where every SQLite database and uploaded file lives. RAPPORT_DATA overrides
  # it; unset, it is storage/ in the app root, as Rails ships. Loaded before
  # Rails boots so config/database.yml and config/storage.yml can use it.
  module DataDir
    APP_ROOT = File.expand_path("../..", __dir__)

    def self.path(*parts)
      base = ENV["RAPPORT_DATA"].to_s.strip
      base = "storage" if base.empty?
      Pathname.new(File.expand_path(base, APP_ROOT)).join(*parts)
    end
  end
end
