require "mcp"
require "json"

module Rapport
  module Mcp
    # Static MCP resources and URI templates for reading live CRM context.
    module Resources
      module_function

      def build_static(actor: nil)
        [
          schema_resource(actor),
          today_resource(actor)
        ]
      end

      def build_templates(actor: nil)
        [
          record_template(actor),
          template_resource_template(actor)
        ]
      end

      def schema_resource(actor)
        MCP::Resource.define(
          uri: "rapport://schema",
          name: "schema",
          title: "Workspace Schema",
          description: "Installed custom fields (grouped by record type), pipelines and stages, saved views, active users, message templates, and follow-up schedules.",
          mime_type: "application/json"
        ) do |server_context: nil|
          Rapport::Records.resolve_user(actor) if actor
          {
            uri: "rapport://schema",
            mimeType: "application/json",
            text: JSON.pretty_generate(Rapport::Records.describe_schema(actor: actor))
          }
        end
      end

      def today_resource(actor)
        MCP::Resource.define(
          uri: "rapport://today",
          name: "today",
          title: "Today Command Center",
          description: "Overdue and due-today tasks, rotting deals, and open deals with no next task.",
          mime_type: "application/json"
        ) do |server_context: nil|
          payload = if actor
            Rapport::Records.today(actor: actor, scope: "mine")
          else
            fallback = User.active.ordered.first
            fallback ? Rapport::Records.today(actor: fallback, scope: "team") : { error: "No active users" }
          end
          {
            uri: "rapport://today",
            mimeType: "application/json",
            text: JSON.pretty_generate(payload)
          }
        end
      end

      def record_template(actor)
        MCP::ResourceTemplate.define(
          uri_template: "rapport://records/{type}/{id}",
          name: "record",
          title: "CRM Record",
          description: "Fetch a single contact, company, deal, task, or activity by type and id.",
          mime_type: "application/json"
        ) do |type:, id:, server_context: nil|
          Rapport::Records.resolve_user(actor) if actor
          kind = Rapport::Records.canonical_type(type)
          payload = Rapport::Records.show(kind, id)
          payload = payload.merge(stage_changes: Rapport::Records.deal_stage_changes(id)) if kind == "deal"
          {
            uri: "rapport://records/#{kind}/#{id}",
            mimeType: "application/json",
            text: JSON.pretty_generate(Server.truncate_payload(payload))
          }
        end
      end

      def template_resource_template(actor)
        MCP::ResourceTemplate.define(
          uri_template: "rapport://templates/{key}",
          name: "message_template",
          title: "Message Template",
          description: "Fetch a message template definition by key (with raw merge variables).",
          mime_type: "application/json"
        ) do |key:, server_context: nil|
          Rapport::Records.resolve_user(actor) if actor
          template = Rapport::Records.find_template!(key)
          payload = {
            id: template.id,
            key: template.key,
            name: template.name,
            kind: template.kind,
            subject: template.subject,
            body: template.body,
            pack_name: template.pack_name,
            archived_at: template.archived_at&.utc&.iso8601
          }
          {
            uri: "rapport://templates/#{template.key}",
            mimeType: "application/json",
            text: JSON.pretty_generate(payload)
          }
        end
      end
    end
  end
end
