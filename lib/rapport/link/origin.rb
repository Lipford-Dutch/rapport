require "uri"

module Rapport
  module Link
    # Origins (SPEC §3.2): scheme, host and port only. `origin` is https, or
    # http for localhost, 127.0.0.1 or [::1] in development. `server_origin`
    # may be http or a private address, which the receiving owner must approve
    # with allow_private on the connection.
    module Origin
      class Invalid < StandardError; end

      LOOPBACK_HOSTS = %w[localhost 127.0.0.1 [::1]].freeze
      LABEL = /[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?/
      HOSTNAME = /\A#{LABEL}(?:\.#{LABEL})*\z/
      ORIGIN_PATTERN = %r{\A(?:https://#{LABEL}(?:\.#{LABEL})*(?::[0-9]{1,5})?|http://(?:localhost|127\.0\.0\.1|\[::1\])(?::[0-9]{1,5})?)\z}
      SERVER_ORIGIN_PATTERN = %r{\Ahttps?://(?:#{LABEL}(?:\.#{LABEL})*|\[[0-9a-f:.]+\])(?::[0-9]{1,5})?\z}

      module_function

      # Strict check of an origin as it arrives on the wire.
      def origin?(value)
        value.is_a?(String) && value.length <= 255 && value.match?(ORIGIN_PATTERN) && valid_port?(value)
      end

      def server_origin?(value)
        value.is_a?(String) && value.length <= 255 && value.match?(SERVER_ORIGIN_PATTERN) && valid_port?(value)
      end

      # A development origin: http on a loopback host (the only http an
      # origin may have).
      def development?(origin)
        origin.to_s.start_with?("http://")
      end

      # What an owner typed or pasted, made into an origin: surrounding space
      # and one trailing slash are dropped, scheme and host lowercased and a
      # default port removed. Anything with a path, query, fragment or
      # credentials is refused rather than cut down.
      def normalize!(raw, server: false)
        text = raw.to_s.strip.delete_suffix("/")
        raise Invalid, "Enter the app's address, such as https://app.example.com." if text.empty?

        uri = URI.parse(text)
        raise Invalid, "The address must start with https://." unless uri.is_a?(URI::HTTP) && uri.host.present?
        raise Invalid, "The address must not contain a user name or password." if uri.userinfo
        if uri.path.present? || uri.query || uri.fragment
          raise Invalid, "Enter only the app's address (scheme, host and port), without a path."
        end

        scheme = uri.scheme.downcase
        host = uri.host.downcase
        host = "[#{host}]" if host.include?(":") && !host.start_with?("[")
        default = scheme == "https" ? 443 : 80
        port = uri.port && uri.port != default ? ":#{uri.port}" : ""
        origin = "#{scheme}://#{host}#{port}"

        ok = server ? server_origin?(origin) : origin?(origin)
        unless ok
          raise Invalid, server ? "The server address must be http:// or https:// with a host name or IP address." :
            "The address must be https://, or http:// only for localhost, 127.0.0.1 or [::1]."
        end
        origin
      rescue URI::Error
        raise Invalid, "That is not a web address."
      end

      # The origin of an absolute URL, or nil.
      def of(url)
        uri = URI.parse(url.to_s)
        return nil unless uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.nil?

        scheme = uri.scheme.downcase
        host = uri.host.downcase
        host = "[#{host}]" if host.include?(":") && !host.start_with?("[")
        default = scheme == "https" ? 443 : 80
        "#{scheme}://#{host}#{uri.port && uri.port != default ? ":#{uri.port}" : ""}"
      rescue URI::Error
        nil
      end

      # True when url belongs to origin exactly (SPEC §3.2: a receiver discards
      # a preview or link whose URL has any other origin).
      def same?(url, origin)
        origin.present? && of(url) == origin && url.to_s.start_with?(origin)
      end

      def valid_port?(value)
        port = value[/:(\d{1,5})\z/, 1]
        port.nil? || port.to_i.between?(1, 65_535)
      end
    end
  end
end
