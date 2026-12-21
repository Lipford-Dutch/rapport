module Rapport
  module Api
    # Generates a dynamic Markdown skill guide (`GET /api/v1/skill.md`) tailored
    # to this instance's installed pack, pipelines, stages, custom fields,
    # message templates, follow-up schedules, and saved views.
    module SkillBuilder
      module_function

      def build(base_url:, user:)
        schema = Rapport::Records.describe_schema(actor: user)
        packs = schema[:installed_packs]
        pack_line = if packs.any?
          packs.map { |p| "`#{p[:name]}` v#{p[:version]}" }.join(", ")
        else
          "none"
        end

        sections = []
        sections << <<~HEADER.chomp
          # rapport CRM — Instance Skill Guide

          - **Instance URL**: `#{base_url}`
          - **Acting Member**: #{user.name} (`#{user.email_address}`, #{user.role})
          - **Installed Packs**: #{pack_line}
          - **MCP Endpoint (Streamable HTTP)**: `#{base_url}/mcp`
          - **REST API Base**: `#{base_url}/api/v1`
          - **OpenAPI 3.1 Spec**: `#{base_url}/api/v1/openapi.json`

          ## Authentication & Safety Rules

          - Send `Authorization: Bearer <token>` on every `/mcp` and `/api/v1` request.
          - Records are **archived, never deleted** (except member-written activities, which may be deleted by their author or an owner).
          - Deals change stage through `move` / `advance` and close through `win` / `lose` / `reopen`; never set `stage_id` or `status` directly in an update.
          - Pass `Idempotency-Key: <unique-key>` on mutating `/api/v1` requests when retrying (concurrent in-progress duplicates return `409`; completed keys replay with `Idempotency-Replayed: true`).
          - JSON request bodies on `/api/v1` and `/mcp` are limited to 1 MiB (`413` if exceeded); rate limits apply per member across all tokens (`429`).
          - When polling `/api/v1/events`, store both `next_since_id` and `epoch` (also in `/api/v1/me`). If `epoch` changes after a backup restore, reset `since_id` to `0` or re-sync from list endpoints.
        HEADER

        sections << format_pipelines(schema[:pipelines])
        sections << format_custom_fields(schema[:custom_fields])
        sections << format_saved_views(schema[:saved_views])
        sections << format_templates(schema[:templates])
        sections << format_schedules(schema[:schedules])
        sections << format_examples(base_url)

        sections.compact.join("\n\n") + "\n"
      end

      def format_pipelines(pipelines)
        lines = [ "## Pipelines & Stages" ]
        if pipelines.empty?
          lines << "No active pipelines configured."
          return lines.join("\n\n")
        end

        pipelines.each do |p|
          primary = p[:primary] ? " (primary)" : ""
          lines << "### #{p[:name]} (`#{p[:key]}`)#{primary}"
          p[:stages].each do |s|
            meta = []
            meta << "#{s[:probability]}%" if s[:probability]
            meta << "rots after #{s[:rotting_days]}d" if s[:rotting_days]
            meta << "hidden" if s[:hidden]
            suffix = meta.any? ? " — #{meta.join(', ')}" : ""
            lines << "- `#{s[:key]}`: #{s[:name]}#{suffix}"
          end
        end
        lines.join("\n")
      end

      def format_custom_fields(custom_fields)
        lines = [ "## Custom Fields" ]
        any_fields = false
        custom_fields.each do |record_type, fields|
          next if fields.empty?

          any_fields = true
          lines << "### #{record_type}"
          fields.each do |f|
            parts = [ f[:field_type] ]
            parts << "group: #{f[:group]}" if f[:group].present?
            parts << "required" if f[:required]
            parts << "options: #{Array(f[:options]).join(', ')}" if Array(f[:options]).any?
            lines << "- `#{f[:key]}` (#{f[:label]}) — #{parts.join('; ')}"
          end
        end
        lines << "No custom fields configured." unless any_fields
        lines.join("\n")
      end

      def format_saved_views(views)
        return nil if views.empty?

        lines = [ "## Saved Views" ]
        views.each do |v|
          lines << "- `#{v[:key]}` (#{v[:record_type]}): #{v[:name]}"
        end
        lines.join("\n")
      end

      def format_templates(templates)
        return nil if templates.empty?

        lines = [ "## Message Templates" ]
        templates.each do |t|
          subj = t[:subject].present? ? " — Subject: #{t[:subject]}" : ""
          lines << "- `#{t[:key]}` [#{t[:kind]}]: #{t[:name]}#{subj}"
        end
        lines.join("\n")
      end

      def format_schedules(schedules)
        return nil if schedules.empty?

        lines = [ "## Follow-Up Task Schedules" ]
        schedules.each do |s|
          lines << "- `#{s[:key]}` [#{s[:start_trigger]}]: #{s[:name]} (#{s[:steps].size} steps)"
        end
        lines.join("\n")
      end

      def format_examples(base_url)
        <<~EXAMPLES.chomp
          ## Quick Examples

          ```bash
          # Check identity & token access level
          curl -H "Authorization: Bearer $RAPPORT_TOKEN" #{base_url}/api/v1/me

          # Fetch Today command center
          curl -H "Authorization: Bearer $RAPPORT_TOKEN" "#{base_url}/api/v1/today?scope=mine"

          # Search records
          curl -H "Authorization: Bearer $RAPPORT_TOKEN" "#{base_url}/api/v1/search?q=renewal"

          # Poll domain events since an event id
          curl -H "Authorization: Bearer $RAPPORT_TOKEN" "#{base_url}/api/v1/events?since_id=0&types=deal.*,task.due&limit=50"

          # Upsert a contact safely with Idempotency-Key
          curl -X POST \\
            -H "Authorization: Bearer $RAPPORT_TOKEN" \\
            -H "Content-Type: application/json" \\
            -H "Idempotency-Key: upsert-contact-1" \\
            -d '{"first_name":"Ada","last_name":"Lovelace","email":"ada@example.com"}' \\
            #{base_url}/api/v1/contacts/upsert
          ```
        EXAMPLES
      end
    end
  end
end
