module Rapport
  class CLI
    module TemplatesCommand
      extend CatalogCommands

      RESOURCE = "template"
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

      def local_rows(include_all)
        scope = include_all ? MessageTemplate.ordered : MessageTemplate.active.ordered
        scope.map { |template| Rapport::Records.template_hash(template).except(:activity_kind).stringify_keys }
      end

      def local_record(key)
        template = Rapport::Records.find_template!(key)
        Rapport::Records.template_hash(template).except(:activity_kind)
      end

      def summary(row)
        [ row["key"], row["kind"], row["name"], row["subject"] ].compact.join("\t")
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
