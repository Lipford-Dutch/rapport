module Rapport
  class CLI
    module DealsCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport deals list [--json] [--all]

        Lists active deals (open, won and lost); --all adds archived ones.
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown deals subcommand: #{subcommand}", text: USAGE_TEXT)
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
        scope = include_all ? Deal.all : Deal.active
        deals = scope.includes(:contact, :stage, :tags).order(:id)

        if json
          cli.out.puts JSON.pretty_generate(deals.map(&:to_cli_hash))
        else
          deals.each do |d|
            state = d.open? ? d.stage.name : d.status
            cli.out.puts [ d.id, d.name, d.contact.full_name, state, format("%.2f", d.value) ].join("\t")
          end
        end
        OK
      end
    end
  end
end

Rapport::CLI.command "deals", "Read deals (list)" do |args, cli|
  Rapport::CLI::DealsCommand.call(args, cli)
end
