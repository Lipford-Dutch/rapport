require "json"

# Public token-authenticated inbound lead capture endpoint:
# POST /hooks/in/:token
# Supports application/json and application/x-www-form-urlencoded payloads,
# optional HMAC-SHA256 signature verification, rate limiting, and size caps.
# The endpoint is public: an oversized, rate-limited or unknown-token request
# is refused before any of its body is read.
class InboundHooksController < ActionController::API
  MAX_PAYLOAD_BYTES = 256 * 1024
  EARLY_CHECKS = %i[ enforce_content_length! enforce_inbound_rate_limit! load_inbound_webhook! read_bounded_body! ].freeze

  before_action :verify_signature!

  rescue_from ActionDispatch::Http::Parameters::ParseError, JSON::ParserError do |e|
    render_problem(status: :bad_request, title: "Bad Request", detail: "Malformed request payload: #{e.message}")
  end

  def create
    payload = parse_inbound_payload!
    result = Rapport::Webhooks::InboundProcessor.new(@inbound_webhook, payload).call

    status = result.action == "created" ? :created : :ok
    render json: {
      status: "accepted",
      action: result.action,
      contact_id: result.contact_id,
      company_id: result.company_id,
      deal_id: result.deal_id,
      activity_id: result.activity_id
    }, status: status
  rescue JSON::ParserError, ActionDispatch::Http::Parameters::ParseError => e
    render_problem(status: :bad_request, title: "Bad Request", detail: "Malformed request payload: #{e.message}")
  rescue Rapport::Records::ValidationError => e
    render_problem(status: :unprocessable_content, title: "Unprocessable Entity", detail: e.message, errors: e.messages)
  rescue ActiveRecord::RecordInvalid => e
    messages = e.record.errors.full_messages
    render_problem(status: :unprocessable_content, title: "Unprocessable Entity", detail: messages.join("; "), errors: messages)
  end

  # Request instrumentation reads the parameters, and so the body, before any
  # before_action runs; these checks come first so a refused request is never read.
  def process_action(*)
    # Until the bounded read, rendering a refusal must not parse the body to
    # look for a format or parameters.
    request.set_header("action_dispatch.request.formats", [ Mime[:json] ])
    request.set_header("action_dispatch.request.request_parameters", {})
    EARLY_CHECKS.each do |check|
      send(check)
      return if performed?
    end
    super
  end

  private
    def enforce_content_length!
      render_too_large if request.get_header("CONTENT_LENGTH").to_i > MAX_PAYLOAD_BYTES
    end

    # Reads at most the limit and one byte (a chunked body has no length), then
    # hands the bytes read on as the body for parsing and signature checks.
    def read_bounded_body!
      data = request.body_stream.read(MAX_PAYLOAD_BYTES + 1).to_s.b
      return render_too_large if data.bytesize > MAX_PAYLOAD_BYTES

      request.set_header("rack.input", StringIO.new(data))
      request.set_header("RAW_POST_DATA", data)
      request.set_header("CONTENT_LENGTH", data.bytesize.to_s)
      request.delete_header("action_dispatch.request.request_parameters")
    end

    def render_too_large
      render_problem(
        status: :content_too_large,
        title: "Payload Too Large",
        detail: "Inbound webhook payload must be at most #{MAX_PAYLOAD_BYTES} bytes."
      )
    end

    def token_param
      request.path_parameters[:token].to_s.strip
    end

    def enforce_inbound_rate_limit!
      rate_limiting(
        to: Rapport::Settings.inbound_webhook_rate_limit,
        within: 1.minute,
        by: -> { "inbound:#{token_param}:#{request.remote_ip}" },
        with: :render_rate_limited,
        store: cache_store,
        name: "inbound_webhook",
        scope: "inbound"
      )
    end

    def load_inbound_webhook!
      @inbound_webhook = InboundWebhook.active.find_by(token: token_param)
      return if @inbound_webhook

      render_problem(status: :not_found, title: "Not Found", detail: "Inbound webhook not found or inactive.")
    end

    def verify_signature!
      return if @inbound_webhook.signing_secret.blank?

      signature = request.headers["X-Rapport-Signature-256"].presence || request.headers["X-Hub-Signature-256"].presence
      timestamp = request.headers["X-Rapport-Timestamp"].presence
      valid = Rapport::Webhooks::Signer.verify_inbound(
        secret: @inbound_webhook.signing_secret,
        body: request.raw_post.to_s,
        signature: signature,
        timestamp: timestamp,
        legacy: @inbound_webhook.accept_legacy_signatures?
      )
      return if valid

      render_problem(status: :unauthorized, title: "Unauthorized", detail: "Invalid or missing webhook signature.")
    end

    def parse_inbound_payload!
      content_type = request.media_type.to_s.downcase
      if content_type.include?("json")
        raw = request.raw_post.to_s
        parsed = raw.strip.empty? ? {} : JSON.parse(raw)
        raise Rapport::Records::ValidationError.new("JSON payload must be an object") unless parsed.is_a?(Hash)

        parsed
      else
        request.request_parameters.to_h
      end
    end

    def render_rate_limited
      response.headers["Retry-After"] = "60"
      render_problem(status: :too_many_requests, title: "Too Many Requests", detail: "Rate limit exceeded; retry after 60 seconds.")
    end

    def render_problem(status:, title:, detail:, errors: nil)
      code = Rack::Utils.status_code(status)
      payload = {
        type: "urn:rapport:problem:#{code}",
        title: title,
        status: code,
        detail: detail,
        instance: request.fullpath
      }
      payload[:errors] = errors if errors.present?
      render json: payload, status: code, content_type: "application/problem+json"
    end
end
