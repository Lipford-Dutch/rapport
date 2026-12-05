require "active_support"
require "active_support/core_ext/object/blank"
require "active_support/values/time_zone"

module Rapport
  # Settings read from the environment, loaded before Rails boots so
  # config/application.rb and config/environments/*.rb can use them. Each
  # reader takes the environment as a hash, so tests pass their own.
  module Settings
    class Error < StandardError; end

    HEALTH_CHECK = ->(request) { request.path == "/up" }
    FALSE_WORDS = %w[false 0 no off].freeze

    module_function

    # Required in production; how to make one is in the message.
    def secret_key_base(env = ENV)
      value = env["SECRET_KEY_BASE"].to_s.strip
      return value if value.length >= 32

      problem = value.empty? ? "SECRET_KEY_BASE is not set" : "SECRET_KEY_BASE is too short (use at least 32 characters)"
      raise Error, "#{problem}. Make one with `openssl rand -hex 64` (or `bin/rails secret`) " \
        "and put it in .env as SECRET_KEY_BASE=<value>; see docs/DEPLOY.md."
    end

    # RAPPORT_TIME_ZONE, else TZ when Rails knows it, else the machine's
    # /etc/localtime zone when Rails knows it, else UTC. "Today" for due dates
    # follows it; database timestamps stay UTC.
    def time_zone(env = ENV, localtime = "/etc/localtime")
      named = env["RAPPORT_TIME_ZONE"].to_s.strip
      if named.present?
        return named if valid_time_zone?(named)

        raise Error, "RAPPORT_TIME_ZONE=#{named} is not a time zone Rails knows. Use an IANA name " \
          "such as America/Chicago or a Rails name such as \"Central Time (US & Canada)\"."
      end

      tz = env["TZ"].to_s.strip.delete_prefix(":")
      return valid_time_zone?(tz) ? tz : "UTC" if tz.present?

      system_zone = system_time_zone(localtime)
      system_zone || "UTC"
    end

    def system_time_zone(localtime = "/etc/localtime")
      return nil if localtime.nil?

      target = localtime.respond_to?(:call) ? localtime.call : resolve_localtime(localtime)
      return nil if target.blank?

      match = target.to_s.match(%r{/zoneinfo(?:\.[^/]+)?/(?:(?:posix|right)/)?(.+)\z})
      zone = match && match[1]
      zone && valid_time_zone?(zone) ? zone : nil
    end

    def resolve_localtime(path)
      return nil unless File.symlink?(path)

      File.realpath(path)
    rescue SystemCallError
      nil
    end

    def valid_time_zone?(name)
      !ActiveSupport::TimeZone[name].nil?
    rescue TZInfo::InvalidTimezoneIdentifier
      false
    end

    # RAPPORT_HOSTS="crm.example.com,.example.org": the Host names the app
    # answers to (a leading dot allows subdomains). Empty: any host.
    def hosts(env = ENV)
      env["RAPPORT_HOSTS"].to_s.split(",").map(&:strip).reject(&:empty?)
    end

    # On unless RAPPORT_ASSUME_SSL is false: the app sits behind a proxy that
    # terminates TLS. Off only for a plain-HTTP trial on localhost.
    def assume_ssl?(env = ENV)
      !FALSE_WORDS.include?(env["RAPPORT_ASSUME_SSL"].to_s.strip.downcase)
    end

    # The health check answers over plain HTTP and to any Host.
    def ssl_options
      { redirect: { exclude: HEALTH_CHECK } }
    end

    def host_authorization
      { exclude: HEALTH_CHECK }
    end
  end
end
