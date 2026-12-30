module Rapport
  class CLI
    module McpCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport mcp [--as EMAIL] [--agent NAME] [--read-only]

        Starts the stdio MCP server. Without --as (or RAPPORT_USER), the server starts
        in read-only mode and exposes no write tools.
      TEXT

      module_function

      def call(args, cli)
        opts = { as: ENV["RAPPORT_USER"], agent: nil, read_only: false }
        parser = OptionParser.new do |o|
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--agent NAME") { |v| opts[:agent] = v }
          o.on("--read-only") { opts[:read_only] = true }
          o.on("-h", "--help") { cli.out.puts(USAGE_TEXT); return OK }
        end

        begin
          parser.parse!(args)
        rescue OptionParser::ParseError => e
          return cli.usage_error(e.message, text: USAGE_TEXT)
        end

        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: USAGE_TEXT) if args.any?

        keep_stdout_for_the_protocol
        cli.boot_rails
        begin
          actor = nil
          if opts[:as].to_s.strip.present?
            actor = Rapport::Records.resolve_user(opts[:as])
          end

          ok = Rapport::Mcp::Server.run_stdio(
            actor: actor,
            agent_name: opts[:agent],
            read_only: opts[:read_only] || actor.nil?,
            err: cli.err
          )
          ok ? OK : ERROR
        rescue Rapport::Records::NotFound => e
          cli.err.puts "rapport: #{e.message}"
          NOT_FOUND
        rescue Rapport::ServerLock::Busy => e
          cli.err.puts "rapport: #{e.message}"
          ERROR
        end
      end

      # The client reads standard output as the protocol, and in production the
      # log goes there too. From here on only the server writes to it, through
      # $stdout; the log and everything else goes to standard error.
      def keep_stdout_for_the_protocol
        $stdout = STDOUT.dup
        STDOUT.reopen(STDERR)
      end
    end
  end
end

Rapport::CLI.command "mcp", "Run the stdio MCP server", usage: Rapport::CLI::McpCommand::USAGE_TEXT, local_only: true do |args, cli|
  Rapport::CLI::McpCommand.call(args, cli)
end
