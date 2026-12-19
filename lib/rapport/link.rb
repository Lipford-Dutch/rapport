module Rapport
  # Link v1: the Lipford-Dutch protocol two independently installed apps use to
  # pair, show previews of each other's records and push signed events. The
  # wire contract is the link-protocol repository's SPEC.md and schemas; the
  # schemas are copied, pinned, into lib/rapport/link/schemas.
  module Link
    PROTOCOL = "link/v1".freeze
    APP = "rapport".freeze
    BASE_PATH = "/api/link/v1".freeze
    DISCOVERY_PATH = "/.well-known/lipford-dutch.json".freeze
    MAX_BODY_BYTES = 1.megabyte
    PREVIEW_TIMEOUT = 3
    CALL_TIMEOUT = 10
    DEFAULT_CACHE_SECONDS = 300
    TIMESTAMP_TOLERANCE = 300
    # The scopes Rapport serves (SPEC §9). Unknown scopes from a peer are kept
    # and shown, but grant nothing here.
    OFFERED_SCOPES = %w[previews:read events:read events:write].freeze
    # The record types a Rapport link may point from (SPEC §11.3).
    LINKABLE_TYPES = %w[Deal Company].freeze

    # A protocol error with its SPEC §10 code and HTTP status. The message is
    # a sentence for a person, never a stack trace.
    class Error < StandardError
      STATUS = {
        "invalid_request" => 400, "protocol_unsupported" => 400, "pairing_code_invalid" => 400,
        "unauthorized" => 401, "connection_revoked" => 401, "signature_invalid" => 401,
        "timestamp_out_of_window" => 401, "scope_missing" => 403, "forbidden" => 403,
        "address_not_allowed" => 403, "not_found" => 404, "idempotency_conflict" => 409,
        "cursor_expired" => 410, "connection_paused" => 423, "rate_limited" => 429,
        "internal_error" => 500
      }.freeze

      attr_reader :code, :retry_after

      def initialize(code, message, retry_after: nil, status: nil)
        @code = code.to_s
        @retry_after = retry_after
        @status = status
        super(message)
      end

      def status
        @status || STATUS.fetch(code, 500)
      end

      def to_document
        error = { code: code, message: message.to_s.gsub(/[[:cntrl:]]/, " ").truncate(500) }
        error[:retry_after] = retry_after.to_i if retry_after
        { error: error }
      end
    end

    module_function

    def version
      Rapport::VERSION
    end

    def scope_list(raw)
      Array(raw).map(&:to_s).map(&:strip).reject(&:empty?).uniq
    end
  end
end
