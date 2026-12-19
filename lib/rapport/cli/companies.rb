module Rapport
  class CLI
    module CompaniesCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport companies list [--json] [--all] [--view KEY] [--limit N] [--offset N]
          bin/rapport companies show <id> [--json]
          bin/rapport companies create [--as EMAIL] [--set k=v ...] [--json-input] [--json]
          bin/rapport companies update <id> [--as EMAIL] [--set k=v ...] [--json-input] [--json]
          bin/rapport companies merge <duplicate-id> --into <id> [--dry-run] [--as EMAIL] [--json]
          bin/rapport companies erase <id> --confirm "DELETE <name>" --as OWNER_EMAIL [--json]

        merge moves everything on the duplicate to the record given by --into,
        fills its blank fields, keeps the duplicate's other values in its notes,
        then deletes the duplicate. --dry-run shows the plan and changes nothing.
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when "show" then RecordHelpers.run_show("companies", rest, cli, usage_text: USAGE_TEXT)
        when "create" then RecordHelpers.run_create("companies", rest, cli, usage_text: USAGE_TEXT)
        when "update" then RecordHelpers.run_update("companies", rest, cli, usage_text: USAGE_TEXT)
        when "merge" then RecordHelpers.run_merge("companies", rest, cli, usage_text: USAGE_TEXT)
        when "erase" then RecordHelpers.run_erase("companies", rest, cli, usage_text: USAGE_TEXT)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown companies subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def list(args, cli)
        RecordHelpers.run_list("companies", args, cli, usage_text: USAGE_TEXT) do |row|
          [ row[:id], row[:name], row[:website], row[:phone] ].compact.join("\t")
        end
      end
    end
  end
end

Rapport::CLI.command "companies", "Manage companies (list, show, create, update, merge, erase)", usage: Rapport::CLI::CompaniesCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::CompaniesCommand.call(args, cli)
end
