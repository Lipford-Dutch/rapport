require "base64"
require "json"

module Api
  module V1
    # Base controller for /api/v1. Provides Bearer token auth, RFC 9457
    # application/problem+json errors, opaque Base64 cursor pagination,
    # Idempotency-Key replay/fingerprinting, and read_only enforcement.
    class BaseController < ActionController::API
      include TokenAuthentication

      before_action :require_write_access!, unless: :read_only_request?
      around_action :handle_idempotency_key, if: :idempotent_request?

      rescue_from Rapport::Records::NotFound, ActiveRecord::RecordNotFound do |e|
        render_problem(status: :not_found, title: "Not Found", detail: e.message, type: "urn:rapport:problem:not_found")
      end

      rescue_from Rapport::Records::Merged do |e|
        render json: {
          type: "urn:rapport:problem:record_merged", title: "Record Merged", status: 410,
          detail: e.message, instance: request.fullpath,
          survivor_id: e.survivor_id, survivor_url: "#{request.base_url}/api/v1/#{e.record_type.pluralize}/#{e.survivor_id}"
        }, status: :gone, content_type: "application/problem+json"
      end

      rescue_from Rapport::Records::ValidationError do |e|
        render_problem(
          status: :unprocessable_content,
          title: "Unprocessable Entity",
          detail: e.message,
          type: "urn:rapport:problem:validation_error",
          errors: e.messages
        )
      end

      rescue_from ActiveRecord::RecordInvalid do |e|
        messages = e.record.errors.full_messages
        render_problem(
          status: :unprocessable_content,
          title: "Unprocessable Entity",
          detail: messages.join("; "),
          type: "urn:rapport:problem:validation_error",
          errors: messages
        )
      end

      rescue_from ActionDispatch::Http::Parameters::ParseError, JSON::ParserError do |e|
        render_problem(status: :bad_request, title: "Bad Request", detail: "Malformed JSON request body: #{e.message}", type: "urn:rapport:problem:bad_request")
      end

      rescue_from ActionController::ParameterMissing do |e|
        render_problem(status: :bad_request, title: "Bad Request", detail: e.message, type: "urn:rapport:problem:bad_request")
      end

      private
        def read_only_request?
          request.get? || request.head?
        end

        def idempotency_key_header
          request.headers["Idempotency-Key"].to_s.strip.presence
        end

        def idempotent_request?
          !read_only_request? && idempotency_key_header.present? && Current.api_token.present?
        end

        def handle_idempotency_key
          key = idempotency_key_header
          if key.length > ApiIdempotencyKey::MAX_KEY_LENGTH
            render_problem(
              status: :bad_request,
              title: "Invalid Idempotency-Key",
              detail: "Idempotency-Key must be at most #{ApiIdempotencyKey::MAX_KEY_LENGTH} characters",
              type: "urn:rapport:problem:invalid_idempotency_key"
            )
            return
          end

          fingerprint = ApiIdempotencyKey.fingerprint(
            method: request.request_method,
            path: request.path,
            raw_body: request.raw_post
          )

          existing = Current.api_token.idempotency_keys.find_by(idempotency_key: key)
          if existing && existing.expires_at <= Time.current
            existing.destroy
            existing = nil
          end

          if existing
            if existing.request_fingerprint != fingerprint
              render_problem(
                status: :unprocessable_content,
                title: "Idempotency-Key Conflict",
                detail: "Idempotency-Key was already used with a different request method, path, or payload.",
                type: "urn:rapport:problem:idempotency_conflict"
              )
              return
            end

            response.headers["Idempotency-Replayed"] = "true"
            render plain: existing.response_body, status: existing.response_status, content_type: existing.response_content_type
            return
          end

          yield

          return if response.status >= 500

          Current.api_token.idempotency_keys.create!(
            idempotency_key: key,
            http_method: request.request_method,
            request_path: request.path,
            request_fingerprint: fingerprint,
            response_status: response.status,
            response_content_type: response.media_type.presence || "application/json",
            response_body: response.body.to_s,
            expires_at: ApiIdempotencyKey::TTL.from_now
          )
        rescue ActiveRecord::RecordNotUnique
          replayed = Current.api_token.idempotency_keys.find_by(idempotency_key: key)
          if replayed && replayed.request_fingerprint == fingerprint
            response.headers["Idempotency-Replayed"] = "true"
            render plain: replayed.response_body, status: replayed.response_status, content_type: replayed.response_content_type
          else
            render_problem(
              status: :unprocessable_content,
              title: "Idempotency-Key Conflict",
              detail: "Idempotency-Key was already used with a different request.",
              type: "urn:rapport:problem:idempotency_conflict"
            )
          end
        end

        def render_unauthorized
          response.headers["WWW-Authenticate"] = 'Bearer realm="rapport"'
          render_problem(
            status: :unauthorized,
            title: "Unauthorized",
            detail: "A valid Bearer API token is required.",
            type: "urn:rapport:problem:unauthorized"
          )
        end

        def render_forbidden(detail = "Forbidden")
          render_problem(
            status: :forbidden,
            title: "Forbidden",
            detail: detail,
            type: "urn:rapport:problem:forbidden"
          )
        end

        def render_rate_limited
          response.headers["Retry-After"] = "60"
          render_problem(
            status: :too_many_requests,
            title: "Too Many Requests",
            detail: "Rate limit exceeded; retry after 60 seconds.",
            type: "urn:rapport:problem:rate_limited"
          )
        end

        def render_problem(status:, title:, detail:, type: nil, errors: nil)
          code = Rack::Utils.status_code(status)
          payload = {
            type: type || "urn:rapport:problem:#{code}",
            title: title,
            status: code,
            detail: detail,
            instance: request.fullpath
          }
          payload[:errors] = errors if errors.present?
          render json: payload, status: code, content_type: "application/problem+json"
        end

        def parse_pagination(default_limit: Rapport::Records::DEFAULT_LIMIT)
          limit = params[:limit].present? ? params[:limit].to_i : default_limit
          limit = limit.clamp(1, Rapport::Records::MAX_LIMIT)
          offset = if params[:cursor].present?
            decode_cursor(params[:cursor])
          elsif params[:offset].present?
            [ params[:offset].to_i, 0 ].max
          else
            0
          end
          [ limit, offset ]
        end

        def encode_cursor(offset)
          Base64.urlsafe_encode64(JSON.generate({ offset: offset }), padding: false)
        end

        def decode_cursor(raw)
          decoded = Base64.urlsafe_decode64(raw.to_s)
          data = JSON.parse(decoded)
          offset = data.is_a?(Hash) ? data["offset"] : nil
          unless offset.is_a?(Integer) && offset >= 0
            raise Rapport::Records::ValidationError.new("Invalid pagination cursor")
          end

          offset
        rescue ArgumentError, JSON::ParserError
          raise Rapport::Records::ValidationError.new("Invalid pagination cursor")
        end

        def render_list(result, limit:, offset:)
          render json: {
            data: result.rows,
            pagination: {
              limit: limit,
              next_cursor: result.has_more ? encode_cursor(offset + limit) : nil,
              has_more: result.has_more
            },
            notes: result.notes
          }
        end

        def parse_boolean(value)
          ActiveModel::Type::Boolean.new.cast(value) == true
        end

        def api_agent_name
          Current.api_token&.effective_agent_name(fallback: "api")
        end

        def json_body_attributes(wrapper_key = nil)
          raw = request.raw_post.to_s
          parsed = raw.strip.empty? ? {} : JSON.parse(raw)
          unless parsed.is_a?(Hash)
            raise Rapport::Records::ValidationError.new("Request body must be a JSON object")
          end

          if wrapper_key && parsed[wrapper_key.to_s].is_a?(Hash)
            parsed[wrapper_key.to_s]
          else
            parsed
          end
        end
    end
  end
end
