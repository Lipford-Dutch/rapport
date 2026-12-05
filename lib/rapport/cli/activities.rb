module Rapport
  class CLI
    module ActivitiesCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport activities list [--json] [--limit N] [--offset N] [--subject-type TYPE] [--subject-id ID]
          bin/rapport activities show <id> [--json]
          bin/rapport activities create [--as EMAIL] [--agent NAME] [--set k=v ...] [--json-input] [--json]
          bin/rapport activities update <id> [--as EMAIL] [--set k=v ...] [--json-input] [--json]
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when "show" then RecordHelpers.run_show("activities", rest, cli, usage_text: USAGE_TEXT)
        when "create" then RecordHelpers.run_create("activities", rest, cli, usage_text: USAGE_TEXT)
        when "update" then RecordHelpers.run_update("activities", rest, cli, usage_text: USAGE_TEXT)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown activities subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def list(args, cli)
        RecordHelpers.run_list("activities", args, cli, usage_text: USAGE_TEXT) do |row|
          [ row[:id], row[:occurred_at], row[:kind], "#{row[:subject_type]}##{row[:subject_id]}", row[:body] ].join("\t")
        end
      end
    end
  end
end

Rapport::CLI.command "activities", "Manage activities (list, show, create, update)", usage: Rapport::CLI::ActivitiesCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::ActivitiesCommand.call(args, cli)
end
