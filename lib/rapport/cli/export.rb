module Rapport
  class CLI
    module ExportCommand
      TYPES = { "contacts" => "Contact", "companies" => "Company", "deals" => "Deal", "tasks" => "Task" }.freeze
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport export <contacts|companies|deals|tasks> [--csv|--json] [--all]
          bin/rapport export <contacts|companies|deals> --view <key> [--as <email>] [--csv|--json]

        Writes every active record (open tasks) to stdout, by id, as CSV (the
        default, with every custom field) or JSON. --all adds archived records
        (and done tasks). --view exports a saved view as its list shows it: its
        filters, sort and custom columns (exit 3 for an unknown key); @me in the
        view is the member named by --as or RAPPORT_USER. CSV cells that start
        with = + - @ are prefixed with '.
      TEXT

      module_function

      def call(args, cli)
        format = "csv"
        include_all = false
        view_key = nil
        as = ENV["RAPPORT_USER"]
        parser = OptionParser.new do |o|
          o.on("--csv") { format = "csv" }
          o.on("--json") { format = "json" }
          o.on("--all") { include_all = true }
          o.on("--view KEY") { |key| view_key = key }
          o.on("--as EMAIL") { |email| as = email }
          o.on("-h", "--help") { return cli.show_help(USAGE_TEXT) }
        end

        begin
          parser.parse!(args)
        rescue OptionParser::ParseError => e
          return cli.usage_error(e.message, text: USAGE_TEXT)
        end

        type, *extra = args
        return cli.usage_error(nil, text: USAGE_TEXT) if type.nil?
        return cli.usage_error("unknown record type: #{type}", text: USAGE_TEXT) unless TYPES.key?(type)
        return cli.usage_error("unexpected arguments: #{extra.join(' ')}", text: USAGE_TEXT) if extra.any?

        record_type = TYPES.fetch(type)
        return cli.usage_error("tasks have no saved views", text: USAGE_TEXT) if view_key && record_type == "Task"
        return cli.usage_error("--view and --all cannot be combined", text: USAGE_TEXT) if view_key && include_all

        cli.boot_rails
        begin
          export =
            if view_key
              user = as.present? ? Rapport::Records.resolve_user(as) : nil
              view = SavedView.visible_to(user).find_by(record_type: record_type, key: view_key)
              return not_found(cli, type, view_key) unless view

              Rapport::Importer::Export.for_saved_view(view, user: user)
            else
              custom = record_type == "Task" ? [] : CustomField.active_for(record_type)
              Rapport::Importer::Export.new(record_type, scope_for(record_type, include_all), custom_fields: custom)
            end
          export.notes.each { |note| cli.err.puts "note: #{note}" }
          write(cli, export, format)
          OK
        rescue Rapport::Records::NotFound => e
          cli.err.puts "rapport: #{e.message}"
          NOT_FOUND
        end
      end

      def write(cli, export, format)
        if format == "json"
          cli.out.puts JSON.pretty_generate(export.records.map(&:to_cli_hash))
        else
          export.lines.each { |line| cli.out.write(line) }
        end
      end

      def not_found(cli, type, key)
        cli.err.puts "rapport: no saved view #{key} for #{type}"
        NOT_FOUND
      end

      def scope_for(record_type, include_all)
        case record_type
        when "Contact" then (include_all ? Contact.all : Contact.active).includes(:company, :tags)
        when "Company" then (include_all ? Company.all : Company.active).includes(:tags)
        when "Deal" then (include_all ? Deal.all : Deal.active).includes(:contact, :company, :owner, :stage, :tags)
        when "Task" then (include_all ? Task.all : Task.open).includes(:owner)
        end.order(:id)
      end
    end
  end
end

Rapport::CLI.command "export", "Export records as CSV or JSON (export <type>)", usage: Rapport::CLI::ExportCommand::USAGE_TEXT, local_only: true do |args, cli|
  Rapport::CLI::ExportCommand.call(args, cli)
end
