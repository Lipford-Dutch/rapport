module Rapport
  class CLI
    module SchedulesCommand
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

      def list(args, cli)
        opts = { include_all: false, json: false }
        parser = OptionParser.new do |o|
          o.on("--all") { opts[:include_all] = true }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: USAGE_TEXT) if args.any?

        rows = if cli.remote?
          Array(cli.remote_client.get("/api/v1/schedules", query: { include_all: opts[:include_all] })["data"])
        else
          res = nil
          code = RecordHelpers.with_records(cli) do
            scope = opts[:include_all] ? TaskSchedule.ordered : TaskSchedule.active.ordered
            res = scope.map do |s|
              {
                "id" => s.id, "key" => s.key, "name" => s.name,
                "start_trigger" => s.start_trigger, "steps" => s.step_list,
                "pack_name" => s.pack_name, "archived_at" => s.archived_at&.utc&.iso8601
              }
            end
            OK
          end
          return code unless code == OK

          res
        end

        if opts[:json]
          cli.out.puts JSON.pretty_generate(rows)
        else
          rows.each { |s| cli.out.puts [ s["key"], s["start_trigger"], s["name"], "#{Array(s['steps']).size} steps" ].join("\t") }
        end
        OK
      end

      def show(args, cli)
        opts = { json: false }
        parser = OptionParser.new { |o| o.on("--json") { opts[:json] = true } }
        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("schedule key or id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1

        if cli.remote?
          body = cli.remote_client.get("/api/v1/schedules/#{RemoteClient.escape(args.first)}")
          RecordHelpers.render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          s = Rapport::Records.find_schedule!(args.first)
          record = {
            id: s.id, key: s.key, name: s.name, start_trigger: s.start_trigger,
            steps: s.step_list, pack_name: s.pack_name, archived_at: s.archived_at&.utc&.iso8601
          }
          RecordHelpers.render_record(record, cli, json: opts[:json])
          OK
        end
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
