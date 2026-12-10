require "base64"
require "openssl"
require "securerandom"

module Rapport
  module Webhooks
    # Signs outbound webhooks using both Standard Webhooks headers
    # (webhook-id, webhook-timestamp, webhook-signature: v1,<base64-HMAC-SHA256>)
    # and Rapport's HMAC-SHA256 header (X-Rapport-Signature-256: sha256=<hex>).
    module Signer
      SECRET_PREFIX = "whsec_"

      module_function

      def generate_secret
        "#{SECRET_PREFIX}#{Base64.strict_encode64(SecureRandom.random_bytes(32))}"
      end

      def headers_for(secret:, event_id:, event_type:, body:, timestamp: Time.now.to_i)
        ts = timestamp.to_i.to_s
        {
          "Content-Type" => "application/json",
          "User-Agent" => "rapport-webhooks/#{Rapport::VERSION}",
          "webhook-id" => event_id.to_s,
          "webhook-timestamp" => ts,
          "webhook-signature" => standard_signature(secret: secret, event_id: event_id, timestamp: ts, body: body),
          "X-Rapport-Event" => event_type.to_s,
          "X-Rapport-Delivery" => event_id.to_s,
          "X-Rapport-Timestamp" => ts,
          "X-Rapport-Signature-256" => rapport_signature(secret: secret, timestamp: ts, body: body)
        }
      end

      # Standard Webhooks v1 signature:
      # v1,<base64(HMAC-SHA256(key_bytes, "#{event_id}.#{timestamp}.#{body}"))>
      def standard_signature(secret:, event_id:, timestamp:, body:)
        key = secret_key_bytes(secret)
        signed_content = "#{event_id}.#{timestamp}.#{body}"
        digest = OpenSSL::HMAC.digest("SHA256", key, signed_content)
        "v1,#{Base64.strict_encode64(digest)}"
      end

      # Custom HMAC-SHA256 signature:
      # sha256=<hex(HMAC-SHA256(secret, "#{timestamp}.#{body}"))>
      def rapport_signature(secret:, timestamp:, body:)
        signed_content = "#{timestamp}.#{body}"
        digest = OpenSSL::HMAC.hexdigest("SHA256", secret.to_s, signed_content)
        "sha256=#{digest}"
      end

      # Verifies an incoming HMAC signature (supports both timestamped
      # "#{timestamp}.#{body}" and raw body "sha256=<hex>").
      def verify_inbound(secret:, body:, signature:, timestamp: nil)
        sig = signature.to_s.strip
        return false if secret.to_s.empty? || sig.empty?

        provided = sig.delete_prefix("sha256=")
        candidates = []
        if timestamp.to_s.strip != ""
          candidates << OpenSSL::HMAC.hexdigest("SHA256", secret.to_s, "#{timestamp.to_s.strip}.#{body}")
        end
        candidates << OpenSSL::HMAC.hexdigest("SHA256", secret.to_s, body.to_s)

        candidates.any? do |expected|
          expected.bytesize == provided.bytesize && ActiveSupport::SecurityUtils.secure_compare(expected, provided)
        end
      end

      def secret_key_bytes(secret)
        raw = secret.to_s
        if raw.start_with?(SECRET_PREFIX)
          Base64.decode64(raw.delete_prefix(SECRET_PREFIX))
        else
          raw
        end
      end
    end
  end
end
