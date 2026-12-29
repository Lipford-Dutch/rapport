require "json"
require "net/http"

module Rapport
  module Link
    # Every outbound Link v1 call (SPEC §3): the host is resolved and checked
    # by Rapport::Webhooks::Address (loopback, private, CGNAT, multicast and
    # unspecified addresses refused unless the connection allows private
    # addresses, link-local and metadata ones always), the socket is pinned to the checked IP,
    # environment proxies are off, redirects are not followed, timeouts are 3 s
    # for previews and 10 s otherwise, and at most 1 MiB of a response is read.
    module Client
      Response = Struct.new(:status, :headers, :body, keyword_init: true) do
        def success?
          status.between?(200, 299)
        end

        def json
          @json ||= JSON.parse(body)
        rescue JSON::ParserError
          nil
        end

        def error_code
          json.is_a?(Hash) && json["error"].is_a?(Hash) ? json["error"]["code"].to_s.presence : nil
        end

        def retry_after
          value = headers["retry-after"].to_s
          value.match?(/\A\d+\z/) ? value.to_i : nil
        end
      end

      # A call that never produced an HTTP answer: blocked address, network
      # error, timeout, redirect or oversized body.
      class Failure < StandardError
        attr_reader :kind

        def initialize(kind, message)
          @kind = kind
          super(message)
        end
      end

      # The real transport: Net::HTTP to the pinned IP with no proxy.
      class NetHttpTransport
        def call(uri:, ip:, request:, timeout:)
          http = Net::HTTP.new(uri.host, uri.port, nil)
          http.ipaddr = ip
          http.use_ssl = uri.scheme == "https"
          http.open_timeout = timeout
          http.read_timeout = timeout
          http.write_timeout = timeout
          http.ssl_timeout = timeout if http.use_ssl?

          status = nil
          headers = {}
          body = +""
          http.start do |conn|
            conn.request(request) do |response|
              status = response.code.to_i
              response.each_header { |k, v| headers[k.downcase] = v }
              response.read_body do |chunk|
                body << chunk
                raise Failure.new(:too_large, "The app's answer was larger than 1 MiB.") if body.bytesize > MAX_BODY_BYTES
              end
            end
          end
          Response.new(status: status, headers: headers, body: body.force_encoding(Encoding::UTF_8))
        end
      end

      class << self
        # Tests swap these for a fake transport and a fixed resolver; the
        # address check itself always runs.
        attr_writer :transport, :resolver

        def transport
          @transport ||= NetHttpTransport.new
        end

        def resolver
          @resolver
        end

        def reset!
          @transport = nil
          @resolver = nil
        end
      end

      module_function

      # base: an origin. Returns a Response for any HTTP answer except a
      # redirect; raises Failure otherwise.
      def call(method, base, path, allow_private:, token: nil, body: nil, headers: {}, timeout: CALL_TIMEOUT)
        uri, ip = guard(base, path, allow_private: allow_private)
        request = build(method, uri, token: token, body: body, headers: headers)
        response = begin
          transport.call(uri: uri, ip: ip, request: request, timeout: timeout)
        rescue Failure
          raise
        rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, Timeout::Error
          raise Failure.new(:timeout, "The app did not answer within #{timeout} seconds.")
        rescue OpenSSL::SSL::SSLError => e
          raise Failure.new(:network, "A secure connection to the app failed (#{e.message.truncate(120)}).")
        rescue SystemCallError, SocketError, IOError, EOFError, Net::HTTPBadResponse => e
          raise Failure.new(:network, "The app could not be reached (#{e.class.name.demodulize}).")
        end

        if response.status.between?(300, 399)
          raise Failure.new(:redirect, "The app answered with a redirect, which Link calls never follow.")
        end
        response
      end

      def guard(base, path, allow_private:)
        Rapport::Webhooks::Address.resolve_and_validate!("#{base}#{path}", allow_local: allow_private, resolver: resolver)
      rescue Rapport::Webhooks::Address::BlockedAddress => e
        beyond_setting = [ Rapport::Webhooks::Address::NeverAllowed, Rapport::Webhooks::Address::UnresolvableHost ].any? { |kind| e.is_a?(kind) }
        hint = " Allow private addresses for this connection to reach it." unless beyond_setting || allow_private
        raise Failure.new(:blocked, "#{e.message.sub(/\AWebhook target/, 'The address')}.#{hint}")
      rescue Rapport::Webhooks::Address::InvalidUrl => e
        raise Failure.new(:blocked, e.message.sub("Webhook URL", "The address"))
      end

      def build(method, uri, token:, body:, headers:)
        klass = { get: Net::HTTP::Get, post: Net::HTTP::Post, delete: Net::HTTP::Delete }.fetch(method)
        request = klass.new(uri.request_uri)
        request["Accept"] = "application/json"
        request["User-Agent"] = "rapport/#{Link.version} (link/v1)"
        request["Authorization"] = "Bearer #{token}" if token
        if body
          request["Content-Type"] = "application/json"
          request.body = body.is_a?(String) ? body : JSON.generate(body)
        end
        headers.each { |k, v| request[k] = v }
        request
      end
    end
  end
end
