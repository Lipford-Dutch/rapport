module Rapport
  class CLI
    module TasksCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport tasks list [--json] [--all] [--limit N] [--offset N]
          bin/rapport tasks show <id> [--json]
          bin/rapport tasks create [--as EMAIL] [--set k=v ...] [--json-input] [--json]
          bin/rapport tasks update <id> [--as EMAIL] [--set k=v ...] [--json-input] [--json]
          bin/rapport tasks complete <id> [--as EMAIL] [--json]

        Lists open tasks; --all adds completed ones.
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when "show" then RecordHelpers.run_show("tasks", rest, cli, usage_text: USAGE_TEXT)
        when "create" then RecordHelpers.run_create("tasks", rest, cli, usage_text: USAGE_TEXT)
        when "update" then RecordHelpers.run_update("tasks", rest, cli, usage_text: USAGE_TEXT)
        when "complete" then complete(rest, cli)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown tasks subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def list(args, cli)
        owners_by_id = nil
        RecordHelpers.run_list("tasks", args, cli, usage_text: USAGE_TEXT) do |row|
          owners_by_id ||= User.pluck(:id, :name).to_h
          [ row[:id], row[:due_on], row[:title], owners_by_id[row[:owner_id]], (row[:completed_at] ? "done" : nil) ].compact.join("\t")
        end
      end

      def complete(args, cli)
        opts = { json: false, as: ENV["RAPPORT_USER"] }
        parser = OptionParser.new do |o|
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("task id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1

        RecordHelpers.with_records(cli) do
          task = Rapport::Records.complete_task(args.first, actor: opts[:as])
          RecordHelpers.render_record(task, cli, json: opts[:json])
          OK
        end
      end
    end
  end
end

Rapport::CLI.command "tasks", "Manage tasks (list, show, create, update, complete)", usage: Rapport::CLI::TasksCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::TasksCommand.call(args, cli)
end
