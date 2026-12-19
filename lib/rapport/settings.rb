require "uri"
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

    def url(env = ENV)
      value = env["RAPPORT_URL"]
      return if value.blank?

      raise Error, URL_ERROR if value.include?("@") || value.include?("%") || value.end_with?(":")

      origin = URI.parse(value)
      return value if origin.is_a?(URI::HTTP) && origin.host.present? &&
        origin.path.empty? && !origin.query && !origin.fragment &&
        origin.port.between?(1, 65535)

      raise Error, URL_ERROR
    rescue URI::Error
      raise Error, URL_ERROR
    end

    URL_ERROR = "RAPPORT_URL must be an HTTP or HTTPS origin such as https://crm.example.com without a trailing slash."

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

    # Public zero-PII discovery endpoints (/llms.txt, /.well-known/rapport.json).
    # On by default; set RAPPORT_PUBLIC_DISCOVERY=false to return 404.
    def public_discovery?(env = ENV)
      !FALSE_WORDS.include?(env["RAPPORT_PUBLIC_DISCOVERY"].to_s.strip.downcase)
    end

    # Requests per minute per API token (or IP before auth) for /api/v1 and /mcp.
    DEFAULT_API_RATE_LIMIT = 300
    DEFAULT_EVENT_RETENTION_DAYS = 30
    DEFAULT_INBOUND_WEBHOOK_RATE_LIMIT = 60
    TRUE_WORDS = %w[true 1 yes on].freeze

    def api_rate_limit(env = ENV)
      raw = env["RAPPORT_API_RATE_LIMIT"].to_s.strip
      return DEFAULT_API_RATE_LIMIT if raw.empty?

      value = Integer(raw, 10)
      value.positive? ? value : DEFAULT_API_RATE_LIMIT
    rescue ArgumentError
      DEFAULT_API_RATE_LIMIT
    end

    # Escape hatch for local development/testing of outbound webhooks against
    # loopback or private IP ranges. Off by default.
    def allow_local_webhooks?(env = ENV)
      TRUE_WORDS.include?(env["RAPPORT_ALLOW_LOCAL_WEBHOOKS"].to_s.strip.downcase)
    end

    # Retention period (in days) for append-only domain_events before daily pruning.
    def event_retention_days(env = ENV)
      raw = env["RAPPORT_EVENT_RETENTION_DAYS"].to_s.strip
      return DEFAULT_EVENT_RETENTION_DAYS if raw.empty?

      value = Integer(raw, 10)
      value.positive? ? value : DEFAULT_EVENT_RETENTION_DAYS
    rescue ArgumentError
      DEFAULT_EVENT_RETENTION_DAYS
    end

    # Requests per minute per inbound webhook token / IP for POST /hooks/in/:token.
    def inbound_webhook_rate_limit(env = ENV)
      raw = env["RAPPORT_INBOUND_WEBHOOK_RATE_LIMIT"].to_s.strip
      return DEFAULT_INBOUND_WEBHOOK_RATE_LIMIT if raw.empty?

      value = Integer(raw, 10)
      value.positive? ? value : DEFAULT_INBOUND_WEBHOOK_RATE_LIMIT
    rescue ArgumentError
      DEFAULT_INBOUND_WEBHOOK_RATE_LIMIT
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
