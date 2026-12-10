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
          bin/rapport tasks reopen <id> [--as EMAIL] [--json]
          bin/rapport tasks reschedule <id> --due-on <YYYY-MM-DD|tomorrow|next_week> [--as EMAIL] [--json]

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
        when "complete" then state_action(:complete, rest, cli)
        when "reopen" then state_action(:reopen, rest, cli)
        when "reschedule" then reschedule(rest, cli)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown tasks subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def list(args, cli)
        owners_by_id = nil
        remote = cli.remote?
        RecordHelpers.run_list("tasks", args, cli, usage_text: USAGE_TEXT) do |row|
          owner_label = if remote
            row[:owner_id] ? "user##{row[:owner_id]}" : nil
          else
            owners_by_id ||= User.pluck(:id, :name).to_h
            owners_by_id[row[:owner_id]]
          end
          [ row[:id], row[:due_on], row[:title], owner_label, (row[:completed_at] ? "done" : nil) ].compact.join("\t")
        end
      end

      def state_action(action, args, cli)
        opts = { json: false, as: cli.env["RAPPORT_USER"] }
        parser = OptionParser.new do |o|
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("task id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1

        if cli.remote?
          body = cli.remote_client.post("/api/v1/tasks/#{args.first}/#{action}", body: {})
          RecordHelpers.render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          task = Rapport::Records.public_send(:"#{action}_task", args.first, actor: opts[:as])
          RecordHelpers.render_record(task, cli, json: opts[:json])
          OK
        end
      end

      def reschedule(args, cli)
        opts = { due_on: nil, json: false, as: cli.env["RAPPORT_USER"] }
        parser = OptionParser.new do |o|
          o.on("--due-on DATE") { |v| opts[:due_on] = v }
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("task id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1
        return cli.usage_error("--due-on is required", text: USAGE_TEXT) if opts[:due_on].to_s.strip.empty?

        if cli.remote?
          body = cli.remote_client.post("/api/v1/tasks/#{args.first}/reschedule", body: { due_on: opts[:due_on] })
          RecordHelpers.render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          task = Rapport::Records.reschedule_task(args.first, due_on: opts[:due_on], actor: opts[:as])
          RecordHelpers.render_record(task, cli, json: opts[:json])
          OK
        end
      end
    end
  end
end

Rapport::CLI.command "tasks", "Manage tasks (list, show, create, update, complete, reopen, reschedule)", usage: Rapport::CLI::TasksCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::TasksCommand.call(args, cli)
end
