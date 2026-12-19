module LinkApi
  # /api/link/v1 (Link v1 SPEC §3, §6, §10): JSON only, bodies capped at
  # 1 MiB, connection bearer tokens looked up by SHA-256 digest, and every
  # non-2xx answer an error.schema.json document. Connection tokens are their
  # own kind: an ApiToken or a session never reaches these routes.
  class BaseController < ActionController::API
    before_action :refuse_large_body
    before_action :authenticate_link_connection!

    # Handlers declared later are tried first.
    rescue_from StandardError, with: :render_internal_error
    rescue_from Rapport::Link::Error, with: :render_link_error
    skip_before_action :authenticate_link_connection!, only: :not_found

    def not_found
      raise Rapport::Link::Error.new("not_found", "There is no such link/v1 route.")
    end

    private
      attr_reader :link_connection

      def refuse_large_body
        size = request.content_length.to_i
        size = request.raw_post.to_s.bytesize if size.zero? && request.body
        return if size <= Rapport::Link::MAX_BODY_BYTES

        raise Rapport::Link::Error.new("invalid_request", "Request bodies are limited to 1 MiB.", status: 413)
      end

      # Unknown token: 401 unauthorized. Revoked: 401 connection_revoked.
      # Paused: 423, except GET/DELETE /connection (allow_paused).
      def authenticate_link_connection!
        scheme, token = request.headers["Authorization"].to_s.split(" ", 2)
        connection = LinkConnection.authenticate(token.to_s.strip) if scheme&.casecmp?("Bearer")
        raise Rapport::Link::Error.new("unauthorized", "Send this connection's token as Authorization: Bearer ldlink_...") unless connection

        if connection.revoked? && !allow_revoked?
          raise Rapport::Link::Error.new("connection_revoked", "This connection was disconnected.")
        end
        if connection.paused? && !allow_paused?
          raise Rapport::Link::Error.new("connection_paused", "This connection is paused (#{connection.status_reason}).")
        end
        @link_connection = connection
      end

      def allow_paused? = false
      def allow_revoked? = false

      # The scope the peer was granted on this install for the route.
      def require_scope!(scope)
        return if link_connection.granted_to_peer?(scope)

        raise Rapport::Link::Error.new("scope_missing", "This connection was not granted #{scope}.")
      end

      def body_document
        Rapport::Link::Inbound.parse(request.raw_post.to_s)
      end

      def render_document(document, status: :ok)
        render json: document, status: status
      end

      def render_link_error(error)
        response.headers["Retry-After"] = error.retry_after.to_s if error.retry_after
        response.headers["WWW-Authenticate"] = 'Bearer realm="link/v1"' if error.status == 401
        render json: error.to_document, status: error.status
      end

      def render_internal_error(error)
        Rails.logger.error("[link] #{error.class}: #{error.message}\n#{Array(error.backtrace).first(10).join("\n")}")
        render json: Rapport::Link::Error.new("internal_error", "Something went wrong on this install.").to_document, status: 500
      end
  end
end
