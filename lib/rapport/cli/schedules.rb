module Rapport
  class CLI
    module SchedulesCommand
      extend CatalogCommands

      RESOURCE = "schedule"
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport schedules list [--all] [--json]
          bin/rapport schedules show <key_or_id> [--json]
          bin/rapport schedules start <key_or_id> --subject-type <deal|contact> --subject-id <id> [--owner-id ID] [--start-date YYYY-MM-DD] [--as EMAIL] [--agent NAME] [--json]
          bin/rapport schedules stop <run_id> [--as EMAIL] [--agent NAME] [--json]

        Lists, inspects, starts, and stops follow-up task schedules.
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when "show" then show(rest, cli)
        when "start" then start_schedule(rest, cli)
        when "stop" then stop_run(rest, cli)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown schedules subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def local_rows(include_all)
        scope = include_all ? TaskSchedule.ordered : TaskSchedule.active.ordered
        scope.map { |schedule| Rapport::Records.schedule_hash(schedule).stringify_keys }
      end

      def local_record(key)
        schedule = Rapport::Records.find_schedule!(key)
        Rapport::Records.schedule_hash(schedule)
      end

      def summary(row)
        [ row["key"], row["start_trigger"], row["name"], "#{Array(row['steps']).size} steps" ].join("\t")
      end

      def start_schedule(args, cli)
        opts = { subject_type: nil, subject_id: nil, owner_id: nil, start_date: nil, as: cli.env["RAPPORT_USER"], agent: nil, json: false }
        parser = OptionParser.new do |o|
          o.on("--subject-type TYPE") { |v| opts[:subject_type] = v }
          o.on("--subject-id ID") { |v| opts[:subject_id] = v }
          o.on("--owner-id ID") { |v| opts[:owner_id] = v }
          o.on("--start-date DATE") { |v| opts[:start_date] = v }
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--agent NAME") { |v| opts[:agent] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("schedule key or id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1
        return cli.usage_error("--subject-type and --subject-id are required", text: USAGE_TEXT) if opts[:subject_type].to_s.empty? || opts[:subject_id].to_s.empty?

        if cli.remote?
          payload = { subject_type: opts[:subject_type], subject_id: opts[:subject_id] }
          payload[:owner_id] = opts[:owner_id] if opts[:owner_id]
          payload[:start_date] = opts[:start_date] if opts[:start_date]
          body = cli.remote_client.post("/api/v1/schedules/#{RemoteClient.escape(args.first)}/start", body: payload)
          RecordHelpers.render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          run = Rapport::Records.start_schedule(
            args.first,
            subject_type: opts[:subject_type],
            subject_id: opts[:subject_id],
            actor: opts[:as],
            owner_id: opts[:owner_id],
            start_date: opts[:start_date],
            agent_name: opts[:agent]
          )
          RecordHelpers.render_record(run, cli, json: opts[:json])
          OK
        end
      end

      def stop_run(args, cli)
        opts = { as: cli.env["RAPPORT_USER"], agent: nil, json: false }
        parser = OptionParser.new do |o|
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--agent NAME") { |v| opts[:agent] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("schedule run id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1

        if cli.remote?
          body = cli.remote_client.post("/api/v1/schedule_runs/#{RemoteClient.escape(args.first)}/stop", body: {})
          RecordHelpers.render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          run = Rapport::Records.stop_schedule_run(args.first, actor: opts[:as], agent_name: opts[:agent])
          RecordHelpers.render_record(run, cli, json: opts[:json])
          OK
        end
      end
    end
  end
end

Rapport::CLI.command "schedules", "Manage follow-up task schedules (list, show, start, stop)", usage: Rapport::CLI::SchedulesCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::SchedulesCommand.call(args, cli)
end
