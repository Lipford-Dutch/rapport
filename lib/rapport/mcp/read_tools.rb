require "mcp"

module Rapport
  module Mcp
    # Read-only MCP tools; always registered whether --read-only is set or not.
    module ReadTools
      RECORD_TYPES = %w[contact company deal task activity].freeze
      READ_ANNOTATIONS = { read_only_hint: true, destructive_hint: false, idempotent_hint: true }.freeze

      module_function

      def build(actor: nil)
        [ search_tool(actor), list_records_tool(actor), get_record_tool(actor), describe_fields_tool(actor) ]
      end

      def search_tool(actor = nil)
        MCP::Tool.define(
          name: "search",
          description: "Full-text search across contacts, companies, deals, and activities (including custom field values and tags).",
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
          description: "List CRM records of one type. Bounded by limit (default 50, max 200) and offset; archived records and completed tasks are excluded unless include_all is true.",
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
            result = Rapport::Records.list_result(
              type,
              include_all: include_all,
              limit: limit,
              offset: offset,
              view: view,
              pipeline: pipeline,
              subject_type: subject_type,
              subject_id: subject_id,
              actor: actor
            )
            Server.json_response(result.notes.any? ? { records: result.rows, notes: result.notes } : result.rows)
          end
        end
      end

      def get_record_tool(actor = nil)
        MCP::Tool.define(
          name: "get_record",
          description: "Fetch a single CRM record by type and id.",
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
            Server.json_response(Rapport::Records.show(type, id))
          end
        end
      end

      def describe_fields_tool(actor = nil)
        MCP::Tool.define(
          name: "describe_fields",
          description: "Describe the installed active custom fields (key, label, type, select options, required, group) and pipeline stages.",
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
                  stages: p.stages.map { |s| { id: s.id, key: s.key, name: s.name, position: s.position } }
                }
              end
            }
            Server.json_response(payload)
          end
        end
      end
    end
  end
end
