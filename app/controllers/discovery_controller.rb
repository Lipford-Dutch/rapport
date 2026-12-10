# Public, zero-PII discovery endpoints for AI agents and tooling:
# - GET /llms.txt
# - GET /.well-known/rapport.json
# Disabled when RAPPORT_PUBLIC_DISCOVERY=false.
class DiscoveryController < ApplicationController
  allow_unauthenticated_access
  allow_before_setup

  before_action :ensure_public_discovery_enabled

  def llms_txt
    base = request.base_url
    body = <<~TEXT
      # rapport

      > Open-source, self-hosted web CRM with Streamable HTTP MCP and REST JSON API.

      ## Endpoints
      - Streamable HTTP MCP: #{base}/mcp
      - REST API v1: #{base}/api/v1
      - OpenAPI 3.1 (authenticated): #{base}/api/v1/openapi.json
      - Instance Skill Guide (authenticated): #{base}/api/v1/skill.md
      - Discovery JSON: #{base}/.well-known/rapport.json

      ## Authentication
      - Create a personal API token under Settings -> API & Agents (or `bin/rapport token create`).
      - Send `Authorization: Bearer rap_<token>` on every `/mcp` and `/api/v1` request.
      - Tokens support `read_only` and `read_write` access levels.

      ## Capabilities
      - Contacts, companies, deals, tasks, activities, saved views, message templates, follow-up schedules, file attachments, reports, and full-text search.
      - After authenticating, call `GET /api/v1/skill.md` or the MCP `describe_schema` tool to inspect this instance's installed pack, pipelines, stages, and custom fields.
    TEXT

    render plain: body, content_type: "text/plain; charset=utf-8"
  end

  def well_known
    base = request.base_url
    render json: {
      name: "rapport",
      version: Rapport::VERSION,
      base_url: base,
      authentication: {
        type: "bearer",
        header: "Authorization",
        prefix: ApiToken::TOKEN_PREFIX,
        access_levels: ApiToken::ACCESS_LEVELS
      },
      endpoints: {
        mcp: "#{base}/mcp",
        api_v1: "#{base}/api/v1",
        openapi: "#{base}/api/v1/openapi.json",
        skill: "#{base}/api/v1/skill.md",
        llms_txt: "#{base}/llms.txt"
      },
      transports: {
        mcp: {
          protocol: "streamable-http",
          stateless: true,
          url: "#{base}/mcp"
        },
        rest: {
          version: "v1",
          url: "#{base}/api/v1"
        }
      }
    }
  end

  private
    def ensure_public_discovery_enabled
      head :not_found unless Rapport::Settings.public_discovery?
    end
end
