module Rapport
  class CLI
    module ExportCommand
      TYPES = { "contacts" => "Contact", "companies" => "Company", "deals" => "Deal", "tasks" => "Task" }.freeze
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport export <contacts|companies|deals|tasks> [--csv|--json] [--all]

        Writes every active record (open tasks) to stdout, by id, as CSV (the
        default, with every custom field) or JSON. --all adds archived records
        (and done tasks). CSV cells that start with = + - @ are prefixed with '.
      TEXT

      module_function

      def call(args, cli)
        format = "csv"
        include_all = false
        parser = OptionParser.new do |o|
          o.on("--csv") { format = "csv" }
          o.on("--json") { format = "json" }
          o.on("--all") { include_all = true }
          o.on("-h", "--help") { return cli.usage_error(nil, text: USAGE_TEXT) }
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

        cli.boot_rails
        record_type = TYPES.fetch(type)
        scope = scope_for(record_type, include_all)
        if format == "json"
          cli.out.puts JSON.pretty_generate(scope.map(&:to_cli_hash))
        else
          custom = record_type == "Task" ? [] : CustomField.active_for(record_type)
          Rapport::Importer::Export.new(record_type, scope, custom_fields: custom).lines.each { |line| cli.out.write(line) }
        end
        OK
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

Rapport::CLI.command "export", "Export records as CSV or JSON (export <type>)" do |args, cli|
  Rapport::CLI::ExportCommand.call(args, cli)
end
