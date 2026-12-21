require "json"
require "net/http"
require "uri"

module Rapport
  class CLI
    # Zero-dependency stdlib Net::HTTP client for /api/v1 used when bin/rapport
    # runs in remote mode (skipping Rails boot for ~50ms CLI startup).
    class RemoteClient
      class Error < StandardError
        attr_reader :status, :detail, :errors

        def initialize(message, status: nil, detail: nil, errors: nil)
          @status = status
          @detail = detail
          @errors = Array(errors)
          super(message)
        end
      end

      class AuthError < Error; end
      class NotFoundError < Error; end
      class ValidationError < Error; end

      OPEN_TIMEOUT = 10
      READ_TIMEOUT = 30

      attr_reader :base_url, :token

      # One path segment, so an id such as "12/archive" or "a b" stays one id.
      def self.escape(segment)
        segment.to_s.b.gsub(/[^A-Za-z0-9_.~-]/n) { |c| format("%%%02X", c.ord) }
      end

      def initialize(base_url:, token:)
        @base_url = base_url.to_s.strip.sub(%r{/+\z}, "")
        @token = token.to_s.strip
        @origin = Config.normalize_origin(@base_url)
        raise AuthError.new("Invalid remote URL: #{@base_url}") unless @origin
      end

      def get(path, query: nil)
        request(:get, path, query: query)
      end

      def post(path, body: nil, query: nil)
        request(:post, path, body: body, query: query)
      end

      def patch(path, body: nil, query: nil)
        request(:patch, path, body: body, query: query)
      end

      def delete(path, query: nil)
        request(:delete, path, query: query)
      end

      private
        def request(method, path, body: nil, query: nil)
          uri = build_uri(path, query)
          # Token-origin pinning check on every request.
          if Config.normalize_origin(uri.to_s) != @origin
            raise AuthError.new("Refusing to send token to different origin: #{uri.host}")
          end

          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = (uri.scheme == "https")
          http.open_timeout = OPEN_TIMEOUT
          http.read_timeout = READ_TIMEOUT

          req_class = case method
          when :get then Net::HTTP::Get
          when :post then Net::HTTP::Post
          when :patch then Net::HTTP::Patch
          when :delete then Net::HTTP::Delete
          else raise ArgumentError, "Unsupported HTTP method: #{method}"
          end

          req = req_class.new(uri.request_uri)
          req["Accept"] = "application/json"
          req["User-Agent"] = "rapport-cli/#{Rapport::VERSION}"
          req["Authorization"] = "Bearer #{@token}" unless @token.empty?

          if body
            req["Content-Type"] = "application/json"
            req.body = JSON.generate(body)
          end

          response = http.request(req)
          handle_response(response)
        rescue SocketError, Errno::ECONNREFUSED, Errno::EHOSTUNREACH, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError => e
          raise Error.new("Could not reach #{@base_url}: #{e.message}")
        end

        def build_uri(path, query)
          clean_path = path.start_with?("/") ? path : "/#{path}"
          uri = URI.parse("#{@base_url}#{clean_path}")
          if query && !query.empty?
            pairs = query.each_with_object([]) do |(k, v), acc|
              next if v.nil? || v == "" || v == false

              acc << [ k.to_s, v == true ? "true" : v.to_s ]
            end
            uri.query = URI.encode_www_form(pairs) if pairs.any?
          end
          uri
        end

        def handle_response(response)
          code = response.code.to_i
          parsed = parse_json(response.body)

          if code.between?(200, 299)
            return parsed unless parsed.nil?

            raise Error.new("#{@base_url} answered #{code} with something that is not JSON; is it a rapport server?", status: code)
          end

          # A body that is not JSON (a proxy's HTML page) is never printed.
          detail = parsed.is_a?(Hash) ? (parsed["detail"] || parsed["title"]) : nil
          detail = detail.to_s.lines.first.to_s.strip
          detail = "HTTP #{code} #{response.message}".strip if detail.empty?
          errors = parsed.is_a?(Hash) ? parsed["errors"] : nil

          case code
          when 401, 403
            raise AuthError.new(detail.to_s, status: code, detail: detail, errors: errors)
          when 404
            raise NotFoundError.new(detail.to_s, status: code, detail: detail, errors: errors)
          when 400, 422
            raise ValidationError.new(detail.to_s, status: code, detail: detail, errors: errors)
          else
            message = detail.start_with?("HTTP #{code}") ? detail : "HTTP #{code}: #{detail}"
            raise Error.new(message, status: code, detail: detail, errors: errors)
          end
        end

        # nil when the body is not JSON.
        def parse_json(raw)
          return {} if raw.nil? || raw.strip.empty?

          JSON.parse(raw)
        rescue JSON::ParserError
          nil
        end
    end
  end
end
