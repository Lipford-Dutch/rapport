require "base64"
require "openssl"

module Rapport
  module Link
    # Standard Webhooks 1.0 symmetric signatures as Link v1 uses them
    # (SPEC §8.2): v1,<base64 HMAC-SHA256(key, "id.timestamp.raw body")>, the
    # key being the base64-decoded part of a whsec_ secret.
    module Signature
      module_function

      def key(secret)
        raw = secret.to_s
        raise ArgumentError, "signing secret must start with whsec_" unless raw.start_with?(Tokens::SECRET_PREFIX)

        Base64.strict_decode64(raw.delete_prefix(Tokens::SECRET_PREFIX))
      end

      def sign(secret:, id:, timestamp:, body:)
        content = "#{id}.#{timestamp}.".b + body.to_s.b
        "v1,#{Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", key(secret), content))}"
      end

      def headers(secret:, id:, body:, timestamp: Time.now.to_i)
        ts = timestamp.to_i.to_s
        {
          "webhook-id" => id.to_s,
          "webhook-timestamp" => ts,
          "webhook-signature" => sign(secret: secret, id: id, timestamp: ts, body: body)
        }
      end

      # Checks the timestamp window, then every v1 entry of the signature
      # header in constant time over the raw body bytes as received. Returns
      # nil when valid, else the SPEC §10 error code.
      def verify(secret:, id:, timestamp:, signature:, body:, now: Time.now.to_i)
        return "signature_invalid" if id.to_s.empty? || signature.to_s.strip.empty?
        ts = timestamp.to_s
        return "timestamp_out_of_window" unless ts.match?(/\A\d{1,12}\z/)
        return "timestamp_out_of_window" if (now.to_i - ts.to_i).abs > TIMESTAMP_TOLERANCE

        expected = sign(secret: secret, id: id, timestamp: ts, body: body).delete_prefix("v1,")
        matched = false
        signature.to_s.split(" ").each do |entry|
          version, value = entry.split(",", 2)
          next unless version == "v1" && value

          matched = true if value.bytesize == expected.bytesize && ActiveSupport::SecurityUtils.secure_compare(value, expected)
        end
        matched ? nil : "signature_invalid"
      rescue ArgumentError
        "signature_invalid"
      end
    end
  end
end
