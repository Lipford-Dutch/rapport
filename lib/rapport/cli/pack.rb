module Rapport
  class CLI
    module PackCommand
      USAGE = <<~TEXT
        Usage:
          bin/rapport pack list
          bin/rapport pack validate <dir>
          bin/rapport pack install <name|dir> [--sample] [--primary] [--force]
          bin/rapport pack export <dir> [--force] [--name <name>]

        install takes a pack's name from `pack list` or the folder of a pack.
      TEXT

      def self.call(args, cli)
        sub, *rest = args
        case sub
        when "list" then list(rest, cli)
        when "validate" then validate(rest, cli)
        when "install" then install(rest, cli)
        when "export" then export(rest, cli)
        else
          cli.usage_error(sub ? "unknown pack subcommand: #{sub}" : nil, text: USAGE)
        end
      end

      def self.list(args, cli)
        return cli.usage_error("pack list takes no arguments", text: USAGE) if args.any?

        cli.boot_rails
        installed = InstalledPack.ordered.to_a
        available = Rapport::Packs::Catalog.available

        cli.out.puts "Installed packs:"
        if installed.any?
          installed.each { |p| cli.out.puts "  #{p.name}\t#{p.version}\t#{p.description}" }
        else
          cli.out.puts "  (none)"
        end

        cli.out.puts "Available packs:"
        if available.any?
          available.each { |p| cli.out.puts "  #{p.name}\t#{p.version}\t#{p.description}" }
        else
          cli.out.puts "  (none)"
        end
        OK
      end

      def self.validate(args, cli)
        return cli.usage_error("pack validate requires <dir>", text: USAGE) unless args.size == 1

        cli.boot_rails(require_database: false)
        pack = Rapport::Packs::Loader.load(args.first)
        errors = Rapport::Packs::Validator.validate(pack)
        if errors.any?
          errors.each { |e| cli.err.puts e }
          return INVALID
        end

        cli.out.puts "Valid pack: #{pack.name} #{pack.version}"
        OK
      end

      def self.install(args, cli)
        sample = false
        force = false
        primary = false
        parser = OptionParser.new do |o|
          o.on("--sample", "Load sample CSV data") { sample = true }
          o.on("--primary", "Make the pack's first pipeline the main one") { primary = true }
          o.on("--force", "Allow reinstall or downgrade") { force = true }
          o.on("-h", "--help") { return cli.show_help(USAGE.chomp) }
        end
        remaining = parser.parse(args)
        return cli.usage_error("pack install requires a pack name or <dir>", text: USAGE) unless remaining.size == 1

        cli.boot_rails
        dir = resolve_dir(remaining.first)
        unless dir
          cli.err.puts "rapport: no pack folder or available pack named #{remaining.first}; see bin/rapport pack list"
          return NOT_FOUND
        end
        result = Rapport::Packs::Installer.install(dir, sample: sample, force: force, primary: primary)
        unless result.success?
          result.errors.each { |e| cli.err.puts e }
          return INVALID
        end

        result.notes.each { |note| cli.err.puts "note: #{note}" }
        status = result.unchanged? ? "already installed (unchanged)" : "installed"
        cli.out.puts "#{result.pack.name} #{result.pack.version} #{status}"
        OK
      rescue OptionParser::InvalidOption => e
        cli.usage_error(e.message, text: USAGE)
      end

      # A folder as given, else an available pack by its name.
      def self.resolve_dir(arg)
        return arg if File.directory?(arg)

        Rapport::Packs::Catalog.find(arg)&.dir&.to_s
      end

      def self.export(args, cli)
        force = false
        name = nil
        parser = OptionParser.new do |o|
          o.on("--force", "Overwrite files in a non-empty directory") { force = true }
          o.on("--name NAME", "The exported pack's name") { |value| name = value }
          o.on("-h", "--help") { return cli.show_help(USAGE.chomp) }
        end
        remaining = parser.parse(args)
        return cli.usage_error("pack export requires <dir>", text: USAGE) unless remaining.size == 1

        cli.boot_rails
        if name && !Rapport::Packs::Schema::NAME_FORMAT.match?(name)
          return cli.usage_error("--name must use lowercase letters, numbers and hyphens", text: USAGE)
        end
        result = Rapport::Packs::Exporter.export(remaining.first, force: force, name: name)
        unless result.success?
          cli.err.puts result.error
          return ERROR
        end
        result.notes.each { |note| cli.err.puts "note: #{note}" }

        cli.out.puts "Exported #{result.files.join(', ')} to #{result.dir}"
        OK
      rescue OptionParser::ParseError => e
        cli.usage_error(e.message, text: USAGE)
      end
    end

    command("pack", "Validate, list, install or export packs", usage: PackCommand::USAGE.chomp, local_only: true) { |args, cli| PackCommand.call(args, cli) }
  end
end
