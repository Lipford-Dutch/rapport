module Rapport
  class CLI
    module ContactsCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport contacts list [--json] [--all]
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown contacts subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def list(args, cli)
        json = false
        include_all = false
        parser = OptionParser.new do |o|
          o.on("--json") { json = true }
          o.on("--all") { include_all = true }
        end

        begin
          parser.parse!(args)
        rescue OptionParser::ParseError => e
          return cli.usage_error(e.message, text: USAGE_TEXT)
        end

        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: USAGE_TEXT) if args.any?

        cli.boot_rails
        scope = include_all ? Contact.all : Contact.active
        contacts = scope.includes(:company, :tags).order(:id)

        if json
          cli.out.puts JSON.pretty_generate(contacts.map(&:to_cli_hash))
        else
          contacts.each do |c|
            cli.out.puts [ c.id, c.full_name, c.email, c.company&.name ].compact.join("\t")
          end
        end
        OK
      end
    end
  end
end

Rapport::CLI.command "contacts", "Read contacts (list)" do |args, cli|
  Rapport::CLI::ContactsCommand.call(args, cli)
end
