module Rapport
  class CLI
    module TemplatesCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport templates list [--all] [--json]
          bin/rapport templates show <key_or_id> [--json]
          bin/rapport templates render <key_or_id> --subject-type <contact|company|deal> --subject-id <id> [--as EMAIL] [--json]

        Lists, inspects, and renders message templates with merge variables.
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when "show" then show(rest, cli)
        when "render" then render_template(rest, cli)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown templates subcommand: #{subcommand}", text: USAGE_TEXT)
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
          Array(cli.remote_client.get("/api/v1/templates", query: { include_all: opts[:include_all] })["data"])
        else
          res = nil
          code = RecordHelpers.with_records(cli) do
            scope = opts[:include_all] ? MessageTemplate.ordered : MessageTemplate.active.ordered
            res = scope.map do |t|
              {
                "id" => t.id, "key" => t.key, "name" => t.name, "kind" => t.kind,
                "subject" => t.subject, "body" => t.body, "pack_name" => t.pack_name,
                "archived_at" => t.archived_at&.utc&.iso8601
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
          rows.each { |t| cli.out.puts [ t["key"], t["kind"], t["name"], t["subject"] ].compact.join("\t") }
        end
        OK
      end

      def show(args, cli)
        opts = { json: false }
        parser = OptionParser.new { |o| o.on("--json") { opts[:json] = true } }
        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("template key or id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1

        if cli.remote?
          body = cli.remote_client.get("/api/v1/templates/#{RemoteClient.escape(args.first)}")
          RecordHelpers.render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          t = Rapport::Records.find_template!(args.first)
          record = {
            id: t.id, key: t.key, name: t.name, kind: t.kind,
            subject: t.subject, body: t.body, pack_name: t.pack_name,
            archived_at: t.archived_at&.utc&.iso8601
          }
          RecordHelpers.render_record(record, cli, json: opts[:json])
          OK
        end
      end

      def render_template(args, cli)
        opts = { subject_type: nil, subject_id: nil, as: cli.env["RAPPORT_USER"], json: false }
        parser = OptionParser.new do |o|
          o.on("--subject-type TYPE") { |v| opts[:subject_type] = v }
          o.on("--subject-id ID") { |v| opts[:subject_id] = v }
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("template key or id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1
        return cli.usage_error("--subject-type and --subject-id are required", text: USAGE_TEXT) if opts[:subject_type].to_s.empty? || opts[:subject_id].to_s.empty?

        if cli.remote?
          body = cli.remote_client.post("/api/v1/templates/#{RemoteClient.escape(args.first)}/render", body: {
            subject_type: opts[:subject_type],
            subject_id: opts[:subject_id]
          })
          RecordHelpers.render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          rendered = Rapport::Records.render_template(
            args.first,
            subject_type: opts[:subject_type],
            subject_id: opts[:subject_id],
            actor: opts[:as]
          )
          RecordHelpers.render_record(rendered, cli, json: opts[:json])
          OK
        end
      end
    end
  end
end

Rapport::CLI.command "templates", "Manage message templates (list, show, render)", usage: Rapport::CLI::TemplatesCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::TemplatesCommand.call(args, cli)
end
