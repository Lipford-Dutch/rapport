require "base64"
require "digest"
require "securerandom"

module Rapport
  module Link
    # Credentials and ids of Link v1 (SPEC §2.4, §4, §5): bearer tokens
    # (ldlink_), one-use pairing codes (ldpair_), Standard Webhooks signing
    # secrets (whsec_), install, connection and event ids.
    module Tokens
      TOKEN_PREFIX = "ldlink_".freeze
      CODE_PREFIX = "ldpair_".freeze
      SECRET_PREFIX = "whsec_".freeze
      # A pairing code is ldpair_ + 8 lookup characters + 16 secret ones; the
      # lookup lets the issuer count failed attempts against one code.
      CODE_LOOKUP_LENGTH = 8
      CODE_SECRET_LENGTH = 16
      CROCKFORD = "0123456789ABCDEFGHJKMNPQRSTVWXYZ".freeze

      module_function

      def token
        "#{TOKEN_PREFIX}#{SecureRandom.base58(44)}"
      end

      def pairing_code
        "#{CODE_PREFIX}#{SecureRandom.base58(CODE_LOOKUP_LENGTH + CODE_SECRET_LENGTH)}"
      end

      # [lookup, digest] for a presented code, or nil when it is not shaped
      # like one of ours.
      def split_code(code)
        raw = code.to_s
        return nil unless raw.match?(/\A#{CODE_PREFIX}[1-9A-HJ-NP-Za-km-z]{#{CODE_LOOKUP_LENGTH + CODE_SECRET_LENGTH}}\z/o)

        [ raw.delete_prefix(CODE_PREFIX)[0, CODE_LOOKUP_LENGTH], digest(raw) ]
      end

      def signing_secret
        "#{SECRET_PREFIX}#{Base64.strict_encode64(SecureRandom.random_bytes(32))}"
      end

      def digest(value)
        Digest::SHA256.hexdigest(value.to_s)
      end

      def instance_id
        "inst_#{ulid}"
      end

      def connection_id
        "conn_#{ulid}"
      end

      def event_id
        "evt_#{ulid}"
      end

      # A ULID: 48 bits of milliseconds and 80 random bits, Crockford base32.
      def ulid(time = Time.now)
        ms = (time.to_r * 1000).to_i
        time_part = 10.times.map { |i| CROCKFORD[(ms >> (5 * (9 - i))) & 31] }.join
        random = SecureRandom.random_bytes(10).unpack1("H*").to_i(16)
        random_part = 16.times.map { |i| CROCKFORD[(random >> (5 * (15 - i))) & 31] }.join
        time_part + random_part
      end
    end
  end
end
