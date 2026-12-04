module Rapport
  class CLI
    module TasksCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport tasks list [--json] [--all]

        Lists open tasks; --all adds completed ones.
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown tasks subcommand: #{subcommand}", text: USAGE_TEXT)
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
        scope = include_all ? Task.all : Task.open
        tasks = scope.includes(:owner).order(:id)

        if json
          cli.out.puts JSON.pretty_generate(tasks.map(&:to_cli_hash))
        else
          tasks.each do |t|
            cli.out.puts [ t.id, t.due_on.iso8601, t.title, t.owner.name, (t.done? ? "done" : nil) ].compact.join("\t")
          end
        end
        OK
      end
    end
  end
end

Rapport::CLI.command "tasks", "Read tasks (list)" do |args, cli|
  Rapport::CLI::TasksCommand.call(args, cli)
end
