require "mcp"

module Rapport
  module Mcp
    # Read-only MCP tools; always registered whether --read-only is set or not.
    module ReadTools
      RECORD_TYPES = %w[contact company deal task activity].freeze
      READ_ANNOTATIONS = { read_only_hint: true, destructive_hint: false, idempotent_hint: true }.freeze

      module_function

      def build(actor: nil)
        [
          search_tool(actor),
          list_records_tool(actor),
          get_record_tool(actor),
          describe_fields_tool(actor),
          describe_schema_tool(actor),
          get_today_tool(actor),
          get_report_tool(actor),
          render_template_tool(actor)
        ]
      end

      def search_tool(actor = nil)
        MCP::Tool.define(
          name: "search",
          description: "Full-text search across contacts, companies, deals, activities, and tasks (including custom field values and tags).",
          annotations: READ_ANNOTATIONS,
          input_schema: {
            properties: {
              query: { type: "string", description: "Search query text." },
              limit: { type: "integer", description: "Max results to return (default 20, max 50)." }
            },
            required: [ "query" ]
          }
        ) do |query:, limit: nil, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("search", extra)
            results = Rapport::Records.search(query, limit: limit)
            Server.json_response(results)
          end
        end
      end

      # actor: who @me means in a saved view.
      def list_records_tool(actor = nil)
        MCP::Tool.define(
          name: "list_records",
          description: "List CRM records of one type. Returns { data, pagination, notes }. Bounded by limit (default 50, max 200) and offset; archived records and completed tasks are excluded unless include_all is true.",
          annotations: READ_ANNOTATIONS,
          input_schema: {
            properties: {
              type: { type: "string", enum: RECORD_TYPES, description: "Record type to list." },
              include_all: { type: "boolean", description: "Include archived records (or completed tasks)." },
              limit: { type: "integer", description: "Max records to return (default 50, max 200)." },
              offset: { type: "integer", description: "Number of records to skip (default 0)." },
              view: { type: "string", description: "Optional saved view key (contacts, companies, deals). In a view, @me means the acting member." },
              pipeline: { type: "string", description: "Optional pipeline key; lists only that pipeline's deals." },
              subject_type: { type: "string", enum: %w[contact company deal], description: "Filter activities by subject type." },
              subject_id: { type: "integer", description: "Filter activities by subject id." }
            },
            required: [ "type" ]
          }
        ) do |type:, include_all: false, limit: nil, offset: 0, view: nil, pipeline: nil, subject_type: nil, subject_id: nil, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("list_records", extra)
            bounded_limit = (limit.nil? ? Rapport::Records::DEFAULT_LIMIT : limit.to_i).clamp(1, Rapport::Records::MAX_LIMIT)
            bounded_offset = [ offset.to_i, 0 ].max
            result = Rapport::Records.list_result(
              type,
              include_all: include_all,
              limit: bounded_limit,
              offset: bounded_offset,
              view: view,
              pipeline: pipeline,
              subject_type: subject_type,
              subject_id: subject_id,
              actor: actor
            )
            Server.json_response(
              data: result.rows,
              pagination: {
                limit: bounded_limit,
                offset: bounded_offset,
                returned: result.rows.size,
                has_more: result.has_more
              },
              notes: result.notes
            )
          end
        end
      end

      def get_record_tool(actor = nil)
        MCP::Tool.define(
          name: "get_record",
          description: "Fetch a single CRM record by type and id. For deals, also includes deal stage change history.",
          annotations: READ_ANNOTATIONS,
          input_schema: {
            properties: {
              type: { type: "string", enum: RECORD_TYPES, description: "Record type." },
              id: { type: "integer", description: "Record id." }
            },
            required: [ "type", "id" ]
          }
        ) do |type:, id:, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("get_record", extra)
            kind = Rapport::Records.canonical_type(type)
            payload = Rapport::Records.show(kind, id)
            payload = payload.merge(stage_changes: Rapport::Records.deal_stage_changes(id)) if kind == "deal"
            Server.json_response(payload)
          end
        end
      end

      def describe_fields_tool(actor = nil)
        MCP::Tool.define(
          name: "describe_fields",
          description: "Describe the installed active custom fields (key, label, type, select options, required, group), pipeline stages, and the active members an owner_id may name (contacts and companies: optional; deals and tasks: required).",
          annotations: READ_ANNOTATIONS,
          input_schema: {
            properties: {
              record_type: {
                type: "string",
                enum: %w[Contact Company Deal contact company deal],
                description: "Optional record type to filter custom fields."
              }
            }
          }
        ) do |record_type: nil, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("describe_fields", extra)
            payload = {
              custom_fields: Rapport::Records.describe_fields(record_type),
              pipelines: Pipeline.active.includes(:stages).ordered.map.with_index do |p, index|
                {
                  id: p.id,
                  key: p.key,
                  name: p.name,
                  primary: index.zero?,
                  stages: p.stages.map do |s|
                    {
                      id: s.id,
                      key: s.key,
                      name: s.name,
                      position: s.position,
                      probability: s.probability,
                      rotting_days: s.rotting_days,
                      hidden: s.hidden?
                    }
                  end
                }
              end,
              members: User.active.order(:name, :id).map { |u| { id: u.id, name: u.name } }
            }
            Server.json_response(payload)
          end
        end
      end

      def describe_schema_tool(actor = nil)
        MCP::Tool.define(
          name: "describe_schema",
          description: "Describe the full workspace schema: custom fields grouped by record type, pipelines and stages (with probability, rotting_days, hidden), saved views, active users, message templates, follow-up schedules, and installed packs.",
          annotations: READ_ANNOTATIONS,
          input_schema: {
            properties: {
              record_type: {
                type: "string",
                enum: %w[Contact Company Deal contact company deal],
                description: "Optional record type to filter custom fields."
              }
            }
          }
        ) do |record_type: nil, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("describe_schema", extra)
            Server.json_response(Rapport::Records.describe_schema(actor: actor, record_type: record_type))
          end
        end
      end

      def get_today_tool(actor = nil)
        MCP::Tool.define(
          name: "get_today",
          description: "Fetch the Today command center snapshot: overdue and due-today tasks, rotting deals, open deals without a next task, and summary totals.",
          annotations: READ_ANNOTATIONS,
          input_schema: {
            properties: {
              scope: {
                type: "string",
                enum: Today::SCOPES,
                description: "Scope: mine (default) or team."
              }
            }
          }
        ) do |scope: "mine", server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("get_today", extra)
            target = actor || User.active.ordered.first
            raise Rapport::Records::MissingActor.new("Acting user required for get_today") unless target

            effective_scope = actor ? scope : "team"
            Server.json_response(Rapport::Records.today(actor: target, scope: effective_scope))
          end
        end
      end

      def get_report_tool(actor = nil)
        MCP::Tool.define(
          name: "get_report",
          description: "Fetch the pipeline report summary: open pipeline by stage, weighted forecast by expected close month, stage conversion and time-in-stage metrics, won/lost by month, lost reasons, and member activity.",
          annotations: READ_ANNOTATIONS,
          input_schema: {
            properties: {
              pipeline: { type: "string", description: "Optional pipeline key (defaults to primary pipeline)." },
              range: {
                type: "string",
                enum: Rapport::Reports::Summary::RANGES.keys,
                description: "Time range: 30d, 90d (default), 12m, or all."
              }
            }
          }
        ) do |pipeline: nil, range: Rapport::Reports::Summary::DEFAULT_RANGE, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("get_report", extra)
            Server.json_response(Rapport::Records.report_summary(pipeline: pipeline, range: range))
          end
        end
      end

      def render_template_tool(actor = nil)
        MCP::Tool.define(
          name: "render_template",
          description: "Render a message template with merge variables filled in for a contact, company, or deal. `unfilled` lists what is still to write before sending: a variable with no value (empty), one the renderer does not know (unknown, left as written), or a [fill-in] in the template.",
          annotations: READ_ANNOTATIONS,
          input_schema: {
            properties: {
              template: { type: "string", description: "Template key (or numeric id)." },
              subject_type: { type: "string", enum: %w[contact company deal Contact Company Deal], description: "Target record type." },
              subject_id: { type: "integer", description: "Target record id." }
            },
            required: [ "template", "subject_type", "subject_id" ]
          }
        ) do |template:, subject_type:, subject_id:, server_context: nil, **extra|
          Server.safely(actor) do
            Server.reject_extra!("render_template", extra)
            target = actor || User.active.ordered.first
            raise Rapport::Records::MissingActor.new("Acting user required for render_template") unless target

            Server.json_response(
              Rapport::Records.render_template(template, subject_type: subject_type, subject_id: subject_id, actor: target)
            )
          end
        end
      end
    end
  end
end
