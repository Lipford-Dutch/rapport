require "mcp"

module Rapport
  module Mcp
    # Write MCP tools; registered only when the server is not read-only.
    module WriteTools
      RECORD_TYPES = %w[contact company deal task activity].freeze
      WRITE_ANNOTATIONS = { read_only_hint: false, destructive_hint: false }.freeze

      module_function

      def build(actor:, explicit_agent:)
        custom_schema = SchemaBuilder.custom_fields_schema
        fields_summary = SchemaBuilder.custom_fields_summary
        stages_summary = SchemaBuilder.stages_summary

        [
          create_record_tool(actor, explicit_agent, custom_schema, fields_summary),
          update_record_tool(actor, explicit_agent, custom_schema, fields_summary),
          move_deal_stage_tool(actor, explicit_agent, stages_summary),
          close_deal_tool(actor, explicit_agent),
          log_activity_tool(actor, explicit_agent),
          complete_task_tool(actor)
        ]
      end

      def create_record_tool(actor, explicit_agent, custom_schema, fields_summary)
        MCP::Tool.define(
          name: "create_record",
          description: "Create a contact, company, deal, task, or activity. Pass standard attributes in `fields`, custom field values in `custom`, and tag names in `tags`.\n\n#{fields_summary}",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              type: { type: "string", enum: RECORD_TYPES, description: "Record type to create." },
              fields: { type: "object", description: "Standard record attributes. #{SchemaBuilder.standard_fields_summary(:create)}." },
              custom: custom_schema,
              tags: { type: "array", items: { type: "string" }, description: "Tag names to assign." }
            },
            required: [ "type" ]
          }
        ) do |type:, fields: nil, custom: nil, tags: nil, server_context: nil, **extra|
          Server.safely do
            attrs = WriteTools.merge_attributes(fields, extra, custom: custom, tags: tags)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            Server.json_response(Rapport::Records.create(type, attrs, actor: actor, agent_name: agent))
          end
        end
      end

      def update_record_tool(actor, explicit_agent, custom_schema, fields_summary)
        MCP::Tool.define(
          name: "update_record",
          description: "Update an existing contact, company, deal, task, or activity. Pass standard attributes in `fields`, custom field values in `custom`, and tag names in `tags`.\n\n#{fields_summary}",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              type: { type: "string", enum: RECORD_TYPES, description: "Record type to update." },
              id: { type: "integer", description: "Record id." },
              fields: { type: "object", description: "Standard record attributes to change. #{SchemaBuilder.standard_fields_summary(:update)}." },
              custom: custom_schema,
              tags: { type: "array", items: { type: "string" }, description: "Replacement tag names." }
            },
            required: [ "type", "id" ]
          }
        ) do |type:, id:, fields: nil, custom: nil, tags: nil, server_context: nil, **extra|
          Server.safely do
            attrs = WriteTools.merge_attributes(fields, extra, custom: custom, tags: tags)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            Server.json_response(Rapport::Records.update(type, id, attrs, actor: actor, agent_name: agent))
          end
        end
      end

      def move_deal_stage_tool(actor, explicit_agent, stages_summary)
        MCP::Tool.define(
          name: "move_deal_stage",
          description: "Move an open deal to another stage in its pipeline and log the move on its timeline.\n\nPipelines and stages:\n#{stages_summary}",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              deal_id: { type: "integer", description: "Deal id." },
              stage_key: { type: "string", description: "Target stage key in the deal's pipeline." }
            },
            required: [ "deal_id", "stage_key" ]
          }
        ) do |deal_id:, stage_key:, server_context: nil, **extra|
          Server.safely do
            Server.reject_extra!("move_deal_stage", extra)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            Server.json_response(Rapport::Records.move_deal(deal_id, stage: stage_key, actor: actor, agent_name: agent))
          end
        end
      end

      def close_deal_tool(actor, explicit_agent)
        MCP::Tool.define(
          name: "close_deal",
          description: "Mark an open deal as won or lost (lost requires a reason) and log it on the timeline.",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              deal_id: { type: "integer", description: "Deal id." },
              outcome: { type: "string", enum: %w[won lost], description: "Close outcome: won or lost." },
              reason: { type: "string", description: "Required when outcome is lost." }
            },
            required: [ "deal_id", "outcome" ]
          }
        ) do |deal_id:, outcome:, reason: nil, server_context: nil, **extra|
          Server.safely do
            Server.reject_extra!("close_deal", extra)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            result = case outcome.to_s.strip.downcase
            when "won"
              Rapport::Records.win_deal(deal_id, actor: actor, agent_name: agent)
            when "lost"
              Rapport::Records.lose_deal(deal_id, reason: reason, actor: actor, agent_name: agent)
            else
              raise Rapport::Records::ValidationError.new("Outcome must be won or lost")
            end
            Server.json_response(result)
          end
        end
      end

      def log_activity_tool(actor, explicit_agent)
        MCP::Tool.define(
          name: "log_activity",
          description: "Log a call, note, meeting, or message on a contact, company, or deal timeline.",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              subject_type: { type: "string", enum: %w[contact company deal Contact Company Deal], description: "Subject record type." },
              subject_id: { type: "integer", description: "Subject record id." },
              kind: { type: "string", enum: Activity::KINDS, description: "Activity kind: note, call, meeting, or message." },
              body: { type: "string", description: "Activity details." },
              occurred_at: { type: "string", description: "Optional ISO 8601 timestamp." }
            },
            required: [ "subject_type", "subject_id", "kind", "body" ]
          }
        ) do |subject_type:, subject_id:, kind:, body:, occurred_at: nil, server_context: nil, **extra|
          Server.safely do
            Server.reject_extra!("log_activity", extra)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            activity = Rapport::Records.log_activity(
              subject_type: subject_type,
              subject_id: subject_id,
              kind: kind,
              body: body,
              actor: actor,
              agent_name: agent,
              occurred_at: occurred_at
            )
            Server.json_response(activity)
          end
        end
      end

      def complete_task_tool(actor)
        MCP::Tool.define(
          name: "complete_task",
          description: "Mark an open task as completed.",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              task_id: { type: "integer", description: "Task id." }
            },
            required: [ "task_id" ]
          }
        ) do |task_id:, server_context: nil, **extra|
          Server.safely do
            Server.reject_extra!("complete_task", extra)
            Server.json_response(Rapport::Records.complete_task(task_id, actor: actor))
          end
        end
      end

      def merge_attributes(fields, extra, custom:, tags:)
        attrs = {}
        attrs.merge!(extra.transform_keys(&:to_s)) if extra.is_a?(Hash)
        attrs.merge!(fields.transform_keys(&:to_s)) if fields.is_a?(Hash)
        attrs["custom"] = custom.transform_keys(&:to_s) if custom.is_a?(Hash)
        attrs["tags"] = tags unless tags.nil?
        attrs
      end
    end
  end
end
