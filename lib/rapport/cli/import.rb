module Rapport
  class CLI
    module ImportCommand
      TYPES = { "contacts" => "Contact", "companies" => "Company", "deals" => "Deal" }.freeze
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport import <contacts|companies|deals> <file.csv> [--map <file>] [--dry-run]

        Imports a UTF-8 CSV file. Columns are matched to fields from their
        headers unless --map names a YAML file of "header: field" lines under
        "columns:". A row that matches an existing record updates it: by
        external_id, else a contact by email and a company by website domain,
        then name. The rest create. --dry-run reports what would happen
        and writes nothing. Exits 4 if any row fails (line numbers on stderr),
        3 if a file is missing. See docs/IMPORT.md.
      TEXT

      module_function

      def call(args, cli)
        map_path = nil
        dry_run = false
        parser = OptionParser.new do |o|
          o.on("--map FILE") { |path| map_path = path }
          o.on("--dry-run") { dry_run = true }
          o.on("-h", "--help") { return cli.show_help(USAGE_TEXT) }
        end

        begin
          parser.parse!(args)
        rescue OptionParser::ParseError => e
          return cli.usage_error(e.message, text: USAGE_TEXT)
        end

        type, path, *extra = args
        return cli.usage_error(nil, text: USAGE_TEXT) if type.nil?
        return cli.usage_error("unknown record type: #{type}", text: USAGE_TEXT) unless TYPES.key?(type)
        return cli.usage_error("give one CSV file", text: USAGE_TEXT) if path.nil? || extra.any?
        return not_found(cli, path) unless File.file?(path)
        return not_found(cli, map_path) if map_path && !File.file?(map_path)

        cli.boot_rails
        run(cli, TYPES.fetch(type), path, map_path, dry_run)
      end

      def run(cli, record_type, path, map_path, dry_run)
        file = Rapport::Importer::CsvFile.read(path)
        mapping = build_mapping(record_type, file, map_path)
        return invalid(cli, mapping.errors) unless mapping.valid?

        user = User.where(role: "owner").order(:id).first || User.order(:id).first
        importer = dry_run ? Rapport::Importer::Preview : Rapport::Importer::Runner
        report = importer.new(file, mapping, user: user).call

        if dry_run
          print_mapping(cli, mapping)
          cli.out.puts mapping.match_summary
        end
        cli.out.puts summary(report, dry_run)
        report.error_lines.each { |line| cli.err.puts line }
        report.ok? ? OK : INVALID
      rescue Rapport::Importer::CsvFile::Error, ArgumentError => e
        invalid(cli, [ e.message ])
      end

      def build_mapping(record_type, file, map_path)
        if map_path
          Rapport::Importer::Mapping.from_yaml(record_type, File.read(map_path), file.headers)
        else
          Rapport::Importer::Mapping.guess(record_type, file.headers)
        end
      end

      def print_mapping(cli, mapping)
        mapping.columns.each { |header, target| cli.out.puts "  #{header} -> #{target}" }
      end

      def summary(report, dry_run)
        if dry_run
          "Dry run: #{report.created} to create, #{report.updated} to update, #{report.unchanged} unchanged, #{report.failed} with errors. Nothing was written."
        else
          "Imported: #{report.created} created, #{report.updated} updated, #{report.unchanged} unchanged, #{report.failed} failed."
        end
      end

      def not_found(cli, path)
        cli.err.puts "rapport: file not found: #{path}"
        NOT_FOUND
      end

      def invalid(cli, messages)
        messages.each { |m| cli.err.puts "rapport: #{m}" }
        INVALID
      end
    end
  end
end

Rapport::CLI.command "import", "Import records from CSV (import <type> <file.csv>)", usage: Rapport::CLI::ImportCommand::USAGE_TEXT, local_only: true do |args, cli|
  Rapport::CLI::ImportCommand.call(args, cli)
end
