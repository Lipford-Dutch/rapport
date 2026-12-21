# Bearer token authentication for /mcp and /api/v1.
# Reads `Authorization: Bearer rap_...`, verifies the SHA-256 digest in
# constant time via ApiToken.authenticate, sets Current.api_token and
# Current.agent_name, debounces last_used_at, and enforces the configurable
# per-minute rate limit.
module TokenAuthentication
  extend ActiveSupport::Concern

  included do
    before_action :refuse_large_body
    before_action :authenticate_api_token!
    before_action :enforce_api_rate_limit
  end

  private
    def refuse_large_body
      limit = max_request_body_bytes
      return unless limit

      if request.content_length.to_i > limit
        render_payload_too_large(limit)
        return
      end

      return unless request.body

      chunk = request.body.read(limit + 1)
      request.body.rewind if request.body.respond_to?(:rewind)
      render_payload_too_large(limit) if chunk && chunk.bytesize > limit
    end

    def max_request_body_bytes
      Rapport::Api::MAX_BODY_BYTES
    end

    def render_payload_too_large(_limit)
      head :content_too_large
    end
    def authenticate_api_token!
      raw = extract_bearer_token
      token = raw.present? ? ApiToken.authenticate(raw) : nil
      unless token
        render_unauthorized
        return
      end

      Current.api_token = token
      Current.agent_name = token.agent_label.presence
      token.touch_last_used!
    end

    def enforce_api_rate_limit
      rate_limiting(
        to: Rapport::Settings.api_rate_limit,
        within: 1.minute,
        by: -> { api_rate_limit_key },
        with: :render_rate_limited,
        store: cache_store,
        name: "api_token",
        scope: "api"
      )
    end

    def api_rate_limit_key
      Current.api_token ? "user:#{Current.api_token.user_id}" : "ip:#{request.remote_ip}"
    end

    def extract_bearer_token
      header = request.headers["Authorization"].to_s
      scheme, token = header.split(" ", 2)
      return nil unless scheme&.casecmp?("Bearer") && token.present?

      token.strip
    end

    def require_write_access!
      return if Current.api_token&.read_write?

      render_forbidden("This token is read-only and cannot perform write operations.")
    end

    def render_unauthorized
      response.headers["WWW-Authenticate"] = 'Bearer realm="rapport"'
      head :unauthorized
    end

    def render_forbidden(_detail = "Forbidden")
      head :forbidden
    end

    def render_rate_limited
      response.headers["Retry-After"] = "60"
      head :too_many_requests
    end
end
