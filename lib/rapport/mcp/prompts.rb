require "mcp"
require "json"

module Rapport
  module Mcp
    # Reusable MCP prompts that pull live CRM context into structured agent instructions.
    module Prompts
      module_function

      def build(actor: nil)
        [
          daily_briefing_prompt(actor),
          draft_followup_prompt(actor),
          prep_for_call_prompt(actor)
        ]
      end

      def daily_briefing_prompt(actor)
        MCP::Prompt.define(
          name: "daily_briefing",
          title: "Daily Briefing",
          description: "Summarize overdue and due-today tasks, rotting deals, and open deals needing a next task.",
          arguments: [
            MCP::Prompt::Argument.new(
              name: "scope",
              description: "Scope: mine (default) or team.",
              required: false
            )
          ]
        ) do |args, server_context: nil|
          scope = (args[:scope] || args["scope"] || "mine").to_s
          target_user = actor ? Rapport::Records.resolve_user(actor) : User.active.ordered.first
          snapshot = target_user ? Rapport::Records.today(actor: target_user, scope: scope) : {}

          MCP::Prompt::Result.new(
            description: "Daily CRM briefing (#{scope})",
            messages: [
              MCP::Prompt::Message.new(
                role: "user",
                content: MCP::Content::Text.new(
                  "Prepare a concise daily briefing from this rapport CRM Today snapshot. " \
                  "Prioritize overdue tasks, rotting deals, and open deals with no next task, and recommend concrete next actions.\n\n" \
                  "```json\n#{JSON.pretty_generate(snapshot)}\n```"
                )
              )
            ]
          )
        end
      end

      def draft_followup_prompt(actor)
        MCP::Prompt.define(
          name: "draft_followup",
          title: "Draft Follow-Up",
          description: "Draft a personalized follow-up message for a contact, company, or deal using recent timeline history and an optional template.",
          arguments: [
            MCP::Prompt::Argument.new(name: "subject_type", description: "contact, company, or deal", required: true),
            MCP::Prompt::Argument.new(name: "subject_id", description: "Numeric record id", required: true),
            MCP::Prompt::Argument.new(name: "template_key", description: "Optional message template key to render as a starting point", required: false),
            MCP::Prompt::Argument.new(name: "goal", description: "Optional goal for the follow-up message", required: false)
          ]
        ) do |args, server_context: nil|
          subject_type = args[:subject_type] || args["subject_type"]
          subject_id = args[:subject_id] || args["subject_id"]
          template_key = (args[:template_key] || args["template_key"]).to_s.strip.presence
          goal = (args[:goal] || args["goal"]).to_s.strip.presence

          record = Rapport::Records.show(subject_type, subject_id)
          recent_activities = Rapport::Records.list(
            "activity",
            subject_type: subject_type,
            subject_id: subject_id,
            limit: 10
          )

          rendered = nil
          if template_key
            target_user = actor ? Rapport::Records.resolve_user(actor) : User.active.ordered.first
            rendered = Rapport::Records.render_template(
              template_key,
              subject_type: subject_type,
              subject_id: subject_id,
              actor: target_user
            ) if target_user
          end

          sections = [
            "Draft a clear, natural follow-up message for this CRM record.",
            goal ? "Goal: #{goal}" : nil,
            "Record:\n```json\n#{JSON.pretty_generate(record)}\n```",
            "Recent activities:\n```json\n#{JSON.pretty_generate(recent_activities)}\n```",
            rendered ? "Rendered template (#{template_key}):\n```json\n#{JSON.pretty_generate(rendered)}\n```" : nil
          ].compact

          MCP::Prompt::Result.new(
            description: "Draft follow-up for #{subject_type} ##{subject_id}",
            messages: [
              MCP::Prompt::Message.new(
                role: "user",
                content: MCP::Content::Text.new(sections.join("\n\n"))
              )
            ]
          )
        end
      end

      def prep_for_call_prompt(actor)
        MCP::Prompt.define(
          name: "prep_for_call",
          title: "Prep for Call",
          description: "Build a concise call-prep brief with record facts, recent timeline, and open tasks.",
          arguments: [
            MCP::Prompt::Argument.new(name: "subject_type", description: "contact, company, or deal", required: true),
            MCP::Prompt::Argument.new(name: "subject_id", description: "Numeric record id", required: true)
          ]
        ) do |args, server_context: nil|
          subject_type = args[:subject_type] || args["subject_type"]
          subject_id = args[:subject_id] || args["subject_id"]

          kind = Rapport::Records.canonical_type(subject_type)
          record = Rapport::Records.show(kind, subject_id)
          activities = if kind == "company"
            Rapport::Records.company_timeline(subject_id, limit: 15).rows
          else
            Rapport::Records.list("activity", subject_type: kind, subject_id: subject_id, limit: 15)
          end
          open_tasks = Task.open
            .where(subject_type: Rapport::Records::Attributes.normalize_subject_type(kind), subject_id: record[:id])
            .ordered
            .map(&:to_cli_hash)

          MCP::Prompt::Result.new(
            description: "Call prep brief for #{kind} ##{subject_id}",
            messages: [
              MCP::Prompt::Message.new(
                role: "user",
                content: MCP::Content::Text.new(
                  "Prepare a concise call-prep brief (key facts, recent history, open tasks, and 3 suggested talking points) for this CRM record.\n\n" \
                  "Record:\n```json\n#{JSON.pretty_generate(record)}\n```\n\n" \
                  "Recent timeline:\n```json\n#{JSON.pretty_generate(activities)}\n```\n\n" \
                  "Open tasks:\n```json\n#{JSON.pretty_generate(open_tasks)}\n```"
                )
              )
            ]
          )
        end
      end
    end
  end
end
