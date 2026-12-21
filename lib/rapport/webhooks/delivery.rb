require "json"
require "net/http"

module Rapport
  module Webhooks
    # Performs a single outbound HTTP POST to a webhook endpoint with:
    # - Strict SSRF + DNS-pinning via Rapport::Webhooks::Address
    # - Proxies disabled (no HTTP_PROXY bypass)
    # - Redirects disabled (3xx treated as non-2xx failure)
    # - Bounded response body read (4 KB cap)
    # - Standard Webhooks + X-Rapport-Signature-256 headers
    module Delivery
      MAX_RESPONSE_BYTES = 4096
      OPEN_TIMEOUT = 5
      READ_TIMEOUT = 10
      WRITE_TIMEOUT = 5

      Result = Data.define(:success, :status_code, :response_body, :duration_ms, :error_message)

      module_function

      def deliver(webhook:, delivery:, allow_local: Rapport::Settings.allow_local_webhooks?, resolver: nil)
        started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        uri, pinned_ip = Address.resolve_and_validate!(webhook.url, allow_local: allow_local, resolver: resolver)

        body = JSON.generate(delivery.payload)
        headers = Signer.headers_for(
          secret: webhook.secret,
          event_id: delivery.event_id,
          event_type: delivery.event_type,
          body: body
        )

        # Passing p_addr = nil explicitly disables environment proxy variables.
        http = Net::HTTP.new(uri.host, uri.port, nil, nil)
        http.ipaddr = pinned_ip
        http.use_ssl = (uri.scheme == "https")
        http.open_timeout = OPEN_TIMEOUT
        http.read_timeout = READ_TIMEOUT
        http.write_timeout = WRITE_TIMEOUT

        request = Net::HTTP::Post.new(uri.request_uri)
        headers.each { |k, v| request[k] = v }
        request.body = body

        status_code = nil
        response_snippet = +""

        http.start do |conn|
          conn.request(request) do |response|
            status_code = response.code.to_i
            response.read_body do |chunk|
              remaining = MAX_RESPONSE_BYTES - response_snippet.bytesize
              if remaining > 0
                response_snippet << chunk.byteslice(0, remaining)
              end
              break if response_snippet.bytesize >= MAX_RESPONSE_BYTES
            end
          end
        end

        duration_ms = elapsed_ms(started_at)
        snippet = response_snippet.encode("UTF-8", invalid: :replace, undef: :replace, replace: "").strip
        success = status_code.between?(200, 299)
        error_msg = success ? nil : "HTTP #{status_code}"

        Result.new(
          success: success,
          status_code: status_code,
          response_body: snippet.presence,
          duration_ms: duration_ms,
          error_message: error_msg
        )
      rescue Address::UnresolvableHost => e
        failed(e.message, started_at)
      rescue Address::InvalidUrl, Address::BlockedAddress
        raise
      rescue StandardError => e
        failed("#{e.class}: #{e.message}", started_at)
      end

      # A failure the delivery job retries with its normal backoff.
      def failed(message, started_at)
        Result.new(success: false, status_code: nil, response_body: nil,
          duration_ms: elapsed_ms(started_at), error_message: message.truncate(500))
      end

      def elapsed_ms(started_at)
        ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).round
      end
    end
  end
end
