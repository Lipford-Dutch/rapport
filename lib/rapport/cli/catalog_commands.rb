module Rapport
  class CLI
    # Templates and schedules share list and show options. Only local calls load Rails.
    module CatalogCommands
      def list(args, cli)
        include_all = json = false
        parser = OptionParser.new do |o|
          o.on("--all") { include_all = true }
          o.on("--json") { json = true }
        end
        parsed = RecordHelpers.parse_args(parser, args, cli, self::USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: self::USAGE_TEXT) if args.any?

        RecordHelpers.with_records_or_remote(cli) do
          rows = if cli.remote?
            Array(cli.remote_client.get("/api/v1/#{self::RESOURCE}s", query: { include_all: include_all })["data"])
          else
            local_rows(include_all)
          end
          if json
            cli.out.puts JSON.pretty_generate(rows)
          else
            rows.each { |row| cli.out.puts summary(row) }
          end
          OK
        end
      end

      def show(args, cli)
        json = false
        parser = OptionParser.new { |o| o.on("--json") { json = true } }
        parsed = RecordHelpers.parse_args(parser, args, cli, self::USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("#{self::RESOURCE} key or id is required", text: self::USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: self::USAGE_TEXT) if args.length > 1

        RecordHelpers.with_records_or_remote(cli) do
          record = if cli.remote?
            body = cli.remote_client.get("/api/v1/#{self::RESOURCE}s/#{RemoteClient.escape(args.first)}")
            body["data"] || body
          else
            local_record(args.first)
          end
          RecordHelpers.render_record(record, cli, json: json)
          OK
        end
      end
    end
  end
end
