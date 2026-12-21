require "mcp"

module Rapport
  module Mcp
    # Write MCP tools; registered only when the server is not read-only.
    module WriteTools
      RECORD_TYPES = %w[contact company deal task activity].freeze
      ARCHIVABLE_TYPES = %w[contact company deal].freeze
      WRITE_ANNOTATIONS = { read_only_hint: false, destructive_hint: false }.freeze
      DESTRUCTIVE_ANNOTATIONS = { read_only_hint: false, destructive_hint: true }.freeze

      module_function

      def build(actor:, explicit_agent:)
        custom_schema = SchemaBuilder.custom_fields_schema
        fields_summary = SchemaBuilder.custom_fields_summary
        stages_summary = SchemaBuilder.stages_summary

        [
          create_record_tool(actor, explicit_agent, custom_schema, fields_summary),
          update_record_tool(actor, explicit_agent, custom_schema, fields_summary),
          upsert_record_tool(actor, explicit_agent, custom_schema, fields_summary),
          archive_record_tool(actor),
          restore_record_tool(actor),
          move_deal_stage_tool(actor, explicit_agent, stages_summary),
          advance_deal_tool(actor, explicit_agent),
          close_deal_tool(actor, explicit_agent),
          reopen_deal_tool(actor, explicit_agent),
          log_activity_tool(actor, explicit_agent),
          pin_activity_tool(actor),
          delete_activity_tool(actor),
          complete_task_tool(actor),
          reopen_task_tool(actor),
          reschedule_task_tool(actor),
          start_schedule_tool(actor, explicit_agent),
          stop_schedule_run_tool(actor, explicit_agent)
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
          Server.safely(actor) do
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
          Server.safely(actor) do
            attrs = WriteTools.merge_attributes(fields, extra, custom: custom, tags: tags)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            Server.json_response(Rapport::Records.update(type, id, attrs, actor: actor, agent_name: agent))
          end
        end
      end

      def upsert_record_tool(actor, explicit_agent, custom_schema, fields_summary)
        MCP::Tool.define(
          name: "upsert_record",
          description: "Create or update a contact, company, or deal by matching external_id (or contact email / company website or name). Returns { action: 'created'|'updated', record }.\n\n#{fields_summary}",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              type: { type: "string", enum: ARCHIVABLE_TYPES, description: "Record type to upsert." },
              match_by: { type: "string", enum: %w[external_id email website name], description: "Optional explicit field to match existing records on." },
              fields: { type: "object", description: "Standard record attributes." },
              custom: custom_schema,
              tags: { type: "array", items: { type: "string" }, description: "Tag names to assign." }
            },
            required: [ "type" ]
          }
        ) do |type:, match_by: nil, fields: nil, custom: nil, tags: nil, server_context: nil, **extra|
          Server.safely(actor) do
            attrs = WriteTools.merge_attributes(fields, extra, custom: custom, tags: tags)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            Server.json_response(Rapport::Records.upsert(type, attrs, match_by: match_by, actor: actor, agent_name: agent))
          end
        end
      end

      def archive_record_tool(actor)
        MCP::Tool.define(
          name: "archive_record",
          description: "Archive a contact, company, or deal (records are archived, never deleted).",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              type: { type: "string", enum: ARCHIVABLE_TYPES, description: "Record type." },
              id: { type: "integer", description: "Record id." }
            },
            required: [ "type", "id" ]
          }
        ) do |type:, id:, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("archive_record", extra)
            Server.json_response(Rapport::Records.archive(type, id, actor: actor))
          end
        end
      end

      def restore_record_tool(actor)
        MCP::Tool.define(
          name: "restore_record",
          description: "Restore an archived contact, company, or deal.",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              type: { type: "string", enum: ARCHIVABLE_TYPES, description: "Record type." },
              id: { type: "integer", description: "Record id." }
            },
            required: [ "type", "id" ]
          }
        ) do |type:, id:, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("restore_record", extra)
            Server.json_response(Rapport::Records.restore(type, id, actor: actor))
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
          Server.safely(actor) do
            Server.reject_extra!("move_deal_stage", extra)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            Server.json_response(Rapport::Records.move_deal(deal_id, stage: stage_key, actor: actor, agent_name: agent))
          end
        end
      end

      def advance_deal_tool(actor, explicit_agent)
        MCP::Tool.define(
          name: "advance_deal",
          description: "Advance an open deal to the next visible stage in its pipeline.",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              deal_id: { type: "integer", description: "Deal id." }
            },
            required: [ "deal_id" ]
          }
        ) do |deal_id:, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("advance_deal", extra)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            Server.json_response(Rapport::Records.advance_deal(deal_id, actor: actor, agent_name: agent))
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
          Server.safely(actor) do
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

      def reopen_deal_tool(actor, explicit_agent)
        MCP::Tool.define(
          name: "reopen_deal",
          description: "Reopen a won or lost deal back to open status.",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              deal_id: { type: "integer", description: "Deal id." }
            },
            required: [ "deal_id" ]
          }
        ) do |deal_id:, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("reopen_deal", extra)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            Server.json_response(Rapport::Records.reopen_deal(deal_id, actor: actor, agent_name: agent))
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
          Server.safely(actor) do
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

      def pin_activity_tool(actor)
        MCP::Tool.define(
          name: "pin_activity",
          description: "Pin or unpin a member-written activity on its subject's timeline (up to 3 pinned per record).",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              activity_id: { type: "integer", description: "Activity id." },
              pinned: { type: "boolean", description: "True to pin (default), false to unpin." }
            },
            required: [ "activity_id" ]
          }
        ) do |activity_id:, pinned: true, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("pin_activity", extra)
            result = pinned ? Rapport::Records.pin_activity(activity_id, actor: actor) : Rapport::Records.unpin_activity(activity_id, actor: actor)
            Server.json_response(result)
          end
        end
      end

      def delete_activity_tool(actor)
        MCP::Tool.define(
          name: "delete_activity",
          description: "Delete a member-written activity (authors can delete their own; owners can delete any; system entries cannot be deleted).",
          annotations: DESTRUCTIVE_ANNOTATIONS,
          input_schema: {
            properties: {
              activity_id: { type: "integer", description: "Activity id." }
            },
            required: [ "activity_id" ]
          }
        ) do |activity_id:, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("delete_activity", extra)
            Server.json_response(Rapport::Records.delete_activity(activity_id, actor: actor))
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
          Server.safely(actor) do
            Server.reject_extra!("complete_task", extra)
            Server.json_response(Rapport::Records.complete_task(task_id, actor: actor))
          end
        end
      end

      def reopen_task_tool(actor)
        MCP::Tool.define(
          name: "reopen_task",
          description: "Reopen a completed task.",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              task_id: { type: "integer", description: "Task id." }
            },
            required: [ "task_id" ]
          }
        ) do |task_id:, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("reopen_task", extra)
            Server.json_response(Rapport::Records.reopen_task(task_id, actor: actor))
          end
        end
      end

      def reschedule_task_tool(actor)
        MCP::Tool.define(
          name: "reschedule_task",
          description: "Reschedule a task's due date using YYYY-MM-DD or a preset (tomorrow, next_week).",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              task_id: { type: "integer", description: "Task id." },
              due_on: { type: "string", description: "New due date (YYYY-MM-DD) or preset: tomorrow, next_week." }
            },
            required: [ "task_id", "due_on" ]
          }
        ) do |task_id:, due_on:, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("reschedule_task", extra)
            Server.json_response(Rapport::Records.reschedule_task(task_id, due_on: due_on, actor: actor))
          end
        end
      end

      def start_schedule_tool(actor, explicit_agent)
        MCP::Tool.define(
          name: "start_schedule",
          description: "Start a follow-up task schedule on a deal or contact, creating one task per step.",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              schedule: { type: "string", description: "Schedule key (or numeric id)." },
              subject_type: { type: "string", enum: %w[contact deal Contact Deal], description: "Target record type (contact or deal)." },
              subject_id: { type: "integer", description: "Target record id." },
              owner_id: { type: "integer", description: "Optional user id to own created tasks." },
              start_date: { type: "string", description: "Optional start date (YYYY-MM-DD, defaults to today)." }
            },
            required: [ "schedule", "subject_type", "subject_id" ]
          }
        ) do |schedule:, subject_type:, subject_id:, owner_id: nil, start_date: nil, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("start_schedule", extra)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            Server.json_response(
              Rapport::Records.start_schedule(
                schedule,
                subject_type: subject_type,
                subject_id: subject_id,
                actor: actor,
                owner_id: owner_id,
                start_date: start_date,
                agent_name: agent
              )
            )
          end
        end
      end

      def stop_schedule_run_tool(actor, explicit_agent)
        MCP::Tool.define(
          name: "stop_schedule_run",
          description: "Stop a running follow-up schedule run and remove its remaining open tasks (completed tasks are kept).",
          annotations: WRITE_ANNOTATIONS,
          input_schema: {
            properties: {
              schedule_run_id: { type: "integer", description: "Schedule run id." }
            },
            required: [ "schedule_run_id" ]
          }
        ) do |schedule_run_id:, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("stop_schedule_run", extra)
            agent = Server.resolve_agent_name(explicit_agent, server_context)
            Server.json_response(
              Rapport::Records.stop_schedule_run(schedule_run_id, actor: actor, agent_name: agent)
            )
          end
        end
      end

      def merge_attributes(fields, extra, custom:, tags:)
        if !fields.nil? && !fields.is_a?(Hash)
          raise Rapport::Records::ValidationError.new("fields must be an object")
        end

        attrs = {}
        attrs.merge!(extra.transform_keys(&:to_s)) if extra.is_a?(Hash)
        attrs.merge!(fields.transform_keys(&:to_s)) if fields.is_a?(Hash)
        unless custom.nil?
          attrs["custom"] = custom.is_a?(Hash) ? custom.transform_keys(&:to_s) : custom
        end
        attrs["tags"] = tags unless tags.nil?
        attrs
      end
    end
  end
end
