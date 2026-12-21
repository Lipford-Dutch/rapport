module Rapport
  class CLI
    module ReportsCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport reports [--pipeline KEY] [--range 30d|90d|12m|all] [--json]

        Shows pipeline report summary (open pipeline, weighted forecast, closed deals, activity).
      TEXT

      module_function

      def call(args, cli)
        opts = { pipeline: nil, range: "90d", json: false }
        parser = OptionParser.new do |o|
          o.on("--pipeline KEY") { |v| opts[:pipeline] = v }
          o.on("--range RANGE") { |v| opts[:range] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: USAGE_TEXT) if args.any?

        data = if cli.remote?
          cli.remote_client.get("/api/v1/reports/summary", query: { pipeline: opts[:pipeline], range: opts[:range] })
        else
          res = nil
          code = RecordHelpers.with_records(cli) do
            res = JSON.parse(JSON.generate(Rapport::Records.report_summary(pipeline: opts[:pipeline], range: opts[:range])))
            OK
          end
          return code unless code == OK

          res
        end

        if opts[:json]
          cli.out.puts JSON.pretty_generate(data)
        else
          print_text(data, cli)
        end
        OK
      end

      def print_text(data, cli)
        pipe = data["pipeline"] || {}
        open_pipe = data["open_pipeline"] || {}
        closed = data["closed"] || {}
        money = MoneyText.formatter(cli)
        cli.out.puts "Pipeline: #{pipe['name']} (#{pipe['key']})  |  Range: #{data['range_label']}"
        cli.out.puts "Open: #{open_pipe['count']} deals (#{money.(open_pipe['value'])}, weighted #{money.(open_pipe['weighted_value'])})"
        cli.out.puts "Closed: #{closed['won_count']} won (#{money.(closed['won_value'])})  |  #{closed['lost_count']} lost (#{money.(closed['lost_value'])})"
        Array(open_pipe["stages"]).each do |st|
          cli.out.puts "  #{st['stage_key']}\t#{st['stage_name']}\t#{st['count']}\t#{money.(st['value'])}"
        end
      end
    end
  end
end

Rapport::CLI.command "reports", "Show pipeline report summary", usage: Rapport::CLI::ReportsCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::ReportsCommand.call(args, cli)
end
