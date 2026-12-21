require "mcp"
require "mcp/server/transports/streamable_http_transport"

# Remote Streamable HTTP MCP endpoint:
#   match "mcp" => "mcp#handle", via: %i[get post delete]
# Stateless per-request server construction ensures custom field schemas,
# pipelines, stages, templates, and schedules are never stale.
class McpController < ActionController::API
  include TokenAuthentication

  def handle
    server = Rapport::Mcp::Server.build(
      actor: Current.user,
      agent_name: Current.agent_name,
      read_only: Current.api_token.read_only?
    )

    transport = MCP::Server::Transports::StreamableHTTPTransport.new(
      server,
      stateless: true,
      enable_json_response: true,
      serve_subscriptions_listen: false,
      dns_rebinding_protection: false
    )

    status, headers, body = transport.call(request.env)
    headers.each { |k, v| response.headers[k] = v }

    payload = +""
    body.each { |chunk| payload << chunk.to_s }
    body.close if body.respond_to?(:close)

    if payload.empty?
      head status
    else
      render plain: payload, status: status, content_type: headers["content-type"] || "application/json"
    end
  end

  private
    def render_unauthorized
      response.headers["WWW-Authenticate"] = 'Bearer realm="rapport"'
      render_jsonrpc_error(code: -32001, message: "Unauthorized: valid Bearer API token required", status: :unauthorized)
    end

    def render_forbidden(detail = "Forbidden")
      render_jsonrpc_error(code: -32003, message: detail, status: :forbidden)
    end

    def render_rate_limited
      response.headers["Retry-After"] = "60"
      render_jsonrpc_error(code: -32029, message: "Rate limit exceeded; retry after 60 seconds", status: :too_many_requests)
    end

    def render_payload_too_large(limit)
      render json: {
        jsonrpc: "2.0",
        id: nil,
        error: {
          code: -32013,
          message: "Payload too large: request body exceeds the #{limit} byte limit"
        }
      }, status: :content_too_large, content_type: "application/json"
    end

    def render_jsonrpc_error(code:, message:, status:)
      render json: {
        jsonrpc: "2.0",
        id: extract_jsonrpc_id,
        error: {
          code: code,
          message: message
        }
      }, status: status, content_type: "application/json"
    end

    def extract_jsonrpc_id
      return nil unless request.post?

      raw = request.raw_post.to_s
      return nil if raw.strip.empty?

      parsed = JSON.parse(raw)
      parsed.is_a?(Hash) ? parsed["id"] : nil
    rescue JSON::ParserError
      nil
    end
end
