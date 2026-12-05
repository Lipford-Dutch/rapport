module Rapport
  class CLI
    module ContactsCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport contacts list [--json] [--all] [--view KEY] [--limit N] [--offset N]
          bin/rapport contacts show <id> [--json]
          bin/rapport contacts create [--as EMAIL] [--set k=v ...] [--json-input] [--json]
          bin/rapport contacts update <id> [--as EMAIL] [--set k=v ...] [--json-input] [--json]
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when "show" then RecordHelpers.run_show("contacts", rest, cli, usage_text: USAGE_TEXT)
        when "create" then RecordHelpers.run_create("contacts", rest, cli, usage_text: USAGE_TEXT)
        when "update" then RecordHelpers.run_update("contacts", rest, cli, usage_text: USAGE_TEXT)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown contacts subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def list(args, cli)
        companies_by_id = nil
        RecordHelpers.run_list("contacts", args, cli, usage_text: USAGE_TEXT) do |row|
          companies_by_id ||= Company.pluck(:id, :name).to_h
          full_name = [ row[:first_name], row[:last_name] ].compact_blank.join(" ")
          [ row[:id], full_name, row[:email], companies_by_id[row[:company_id]] ].compact.join("\t")
        end
      end
    end
  end
end

Rapport::CLI.command "contacts", "Manage contacts (list, show, create, update)", usage: Rapport::CLI::ContactsCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::ContactsCommand.call(args, cli)
end
