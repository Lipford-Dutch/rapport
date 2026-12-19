module Rapport
  class CLI
    module ContactsCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport contacts list [--json] [--all] [--view KEY] [--limit N] [--offset N]
          bin/rapport contacts show <id> [--json]
          bin/rapport contacts create [--as EMAIL] [--set k=v ...] [--json-input] [--json]
          bin/rapport contacts update <id> [--as EMAIL] [--set k=v ...] [--json-input] [--json]
          bin/rapport contacts merge <duplicate-id> --into <id> [--dry-run] [--as EMAIL] [--json]
          bin/rapport contacts erase <id> --confirm "DELETE <name>" --as OWNER_EMAIL [--json]

        merge moves everything on the duplicate to the record given by --into,
        fills its blank fields, keeps the duplicate's other values in its notes,
        then deletes the duplicate. --dry-run shows the plan and changes nothing.
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when "show" then RecordHelpers.run_show("contacts", rest, cli, usage_text: USAGE_TEXT)
        when "create" then RecordHelpers.run_create("contacts", rest, cli, usage_text: USAGE_TEXT)
        when "update" then RecordHelpers.run_update("contacts", rest, cli, usage_text: USAGE_TEXT)
        when "merge" then RecordHelpers.run_merge("contacts", rest, cli, usage_text: USAGE_TEXT)
        when "erase" then RecordHelpers.run_erase("contacts", rest, cli, usage_text: USAGE_TEXT)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown contacts subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def list(args, cli)
        companies_by_id = nil
        remote = cli.remote?
        RecordHelpers.run_list("contacts", args, cli, usage_text: USAGE_TEXT) do |row|
          company_name = if remote
            row[:company_id] ? "company##{row[:company_id]}" : nil
          else
            companies_by_id ||= Company.pluck(:id, :name).to_h
            companies_by_id[row[:company_id]]
          end
          full_name = [ row[:first_name], row[:last_name] ].compact.map(&:to_s).reject(&:empty?).join(" ")
          [ row[:id], full_name, row[:email], company_name ].compact.join("\t")
        end
      end
    end
  end
end

Rapport::CLI.command "contacts", "Manage contacts (list, show, create, update, merge, erase)", usage: Rapport::CLI::ContactsCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::ContactsCommand.call(args, cli)
end
