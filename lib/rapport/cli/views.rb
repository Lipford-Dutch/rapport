module Rapport
  class CLI
    module ViewsCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport views list [--record-type contact|company|deal] [--json]
          bin/rapport views show <key_or_id> [--json]

        Lists and inspects saved views.
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when "show" then show(rest, cli)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown views subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def visible_views(cli)
        email = cli.env["RAPPORT_USER"].presence
        SavedView.visible_to(email && Rapport::Records.resolve_user(email))
      end

      def list(args, cli)
        opts = { record_type: nil, json: false }
        parser = OptionParser.new do |o|
          o.on("--record-type TYPE") { |v| opts[:record_type] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: USAGE_TEXT) if args.any?

        rows = if cli.remote?
          Array(cli.remote_client.get("/api/v1/saved_views", query: { record_type: opts[:record_type] })["data"])
        else
          res = nil
          code = RecordHelpers.with_records(cli) do
            scope = visible_views(cli).ordered
            if opts[:record_type]
              normalized = Rapport::Records::Attributes.normalize_subject_type(opts[:record_type])
              scope = scope.for_record_type(normalized)
            end
            res = scope.map do |v|
              {
                "id" => v.id, "key" => v.key, "name" => v.name, "record_type" => v.record_type,
                "filters" => v.filters, "sort" => v.sort, "columns" => v.columns,
                "group_by" => v.group_by, "pack_name" => v.pack_name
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
          rows.each { |v| cli.out.puts [ v["key"], v["record_type"], v["name"] ].join("\t") }
        end
        OK
      end

      def show(args, cli)
        opts = { json: false }
        parser = OptionParser.new { |o| o.on("--json") { opts[:json] = true } }
        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("saved view key or id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1

        if cli.remote?
          body = cli.remote_client.get("/api/v1/saved_views/#{RemoteClient.escape(args.first)}")
          RecordHelpers.render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          views = visible_views(cli)
          parsed_id = Rapport::Records::Attributes.parse_id(args.first)
          found = parsed_id ? views.find_by(id: parsed_id) : nil
          found ||= views.find_by(key: args.first.to_s.strip.downcase)
          raise Rapport::Records::NotFound.new("Saved view '#{args.first}' not found") unless found

          record = {
            id: found.id, key: found.key, name: found.name, record_type: found.record_type,
            filters: found.filters, sort: found.sort, columns: found.columns,
            group_by: found.group_by, pack_name: found.pack_name
          }
          RecordHelpers.render_record(record, cli, json: opts[:json])
          OK
        end
      end
    end
  end
end

Rapport::CLI.command "views", "Inspect saved views (list, show)", usage: Rapport::CLI::ViewsCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::ViewsCommand.call(args, cli)
end
