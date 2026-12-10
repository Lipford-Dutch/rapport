module Rapport
  class CLI
    module EventsCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport events list [--since-id N] [--types t1,t2] [--limit N] [--json]

        Lists append-only domain events ordered by id ascending.
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown events subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def list(args, cli)
        opts = { since_id: nil, types: nil, limit: 50, json: false }
        parser = OptionParser.new do |o|
          o.on("--since-id N", Integer) { |v| opts[:since_id] = v }
          o.on("--types LIST") { |v| opts[:types] = v }
          o.on("--limit N", Integer) { |v| opts[:limit] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: USAGE_TEXT) if args.any?

        if cli.remote?
          body = cli.remote_client.get("/api/v1/events", query: {
            since_id: opts[:since_id],
            types: opts[:types],
            limit: opts[:limit]
          })
          rows = Array(body["data"])
          render_events(rows, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          limit = opts[:limit].to_i.clamp(1, 200)
          scope = DomainEvent.ordered
          scope = scope.since(opts[:since_id]) if opts[:since_id]
          scope = scope.matching_types(opts[:types]) if opts[:types]
          rows = scope.limit(limit).map { |e| JSON.parse(JSON.generate(e.to_cli_hash)) }
          render_events(rows, cli, json: opts[:json])
          OK
        end
      end

      def render_events(rows, cli, json:)
        if json
          cli.out.puts JSON.pretty_generate(rows)
        else
          rows.each do |e|
            cli.out.puts [ e["id"], e["occurred_at"], e["event_type"], "#{e['subject_type']}##{e['subject_id']}" ].join("\t")
          end
        end
      end
    end
  end
end

Rapport::CLI.command "events", "Pull domain events (events list)", usage: Rapport::CLI::EventsCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::EventsCommand.call(args, cli)
end
