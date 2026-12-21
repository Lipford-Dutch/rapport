module Rapport
  class CLI
    module TodayCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport today [--scope mine|team] [--as EMAIL] [--json]

        Shows the Today command center: overdue/due tasks, rotting deals, and taskless deals.
      TEXT

      module_function

      def call(args, cli)
        opts = { scope: "mine", as: cli.env["RAPPORT_USER"], json: false }
        parser = OptionParser.new do |o|
          o.on("--scope SCOPE") { |v| opts[:scope] = v }
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: USAGE_TEXT) if args.any?

        data = if cli.remote?
          cli.remote_client.get("/api/v1/today", query: { scope: opts[:scope] })
        else
          res = nil
          code = RecordHelpers.with_records(cli) do
            res = JSON.parse(JSON.generate(Rapport::Records.today(actor: opts[:as], scope: opts[:scope])))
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
        summary = data["summary"] || {}
        cli.out.puts "Today (#{data['date']}, scope: #{data['scope']})"
        cli.out.puts "Open deals: #{summary['open_count']} (#{money(summary['open_value'])})  |  Due/overdue tasks: #{summary['attention_count']}  |  Taskless deals: #{summary['taskless_count']}"

        tasks = Array(data["tasks"])
        if tasks.any?
          cli.out.puts ""
          cli.out.puts "Tasks:"
          tasks.each { |t| cli.out.puts "  #{t['id']}\t#{t['due_on']}\t#{t['title']}" }
        end

        rotting = Array(data["rotting_deals"])
        if rotting.any?
          cli.out.puts ""
          cli.out.puts "Rotting deals:"
          rotting.each { |d| cli.out.puts "  #{d['id']}\t#{d['name']}\t#{d['stage_key']}\t#{money(d['value'])}" }
        end
      end

      # As the web app shows money: $1,452,990.00.
      def money(value)
        amount = value.to_s.empty? ? 0.0 : Float(value)
        whole, cents = format("%.2f", amount.abs).split(".")
        "#{'-' if amount.negative?}$#{whole.reverse.scan(/\d{1,3}/).join(',').reverse}.#{cents}"
      rescue ArgumentError, TypeError
        value.to_s
      end
    end
  end
end

Rapport::CLI.command "today", "Show Today command center (tasks, rotting & taskless deals)", usage: Rapport::CLI::TodayCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::TodayCommand.call(args, cli)
end
