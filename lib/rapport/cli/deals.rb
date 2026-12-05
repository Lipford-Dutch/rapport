module Rapport
  class CLI
    module DealsCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport deals list [--json] [--all] [--pipeline KEY] [--view KEY] [--as EMAIL] [--limit N] [--offset N]
          bin/rapport deals show <id> [--json]
          bin/rapport deals create [--as EMAIL] [--set k=v ...] [--json-input] [--json]
          bin/rapport deals update <id> [--as EMAIL] [--set k=v ...] [--json-input] [--json]
          bin/rapport deals move <id> --stage <key> [--as EMAIL] [--agent NAME] [--json]
          bin/rapport deals win <id> [--as EMAIL] [--agent NAME] [--json]
          bin/rapport deals lose <id> --reason <text> [--as EMAIL] [--agent NAME] [--json]

        Lists active deals (open, won and lost); --all adds archived ones.
        --pipeline lists one pipeline's deals; --as names who @me means in a view.
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "list" then list(rest, cli)
        when "show" then RecordHelpers.run_show("deals", rest, cli, usage_text: USAGE_TEXT)
        when "create" then RecordHelpers.run_create("deals", rest, cli, usage_text: USAGE_TEXT)
        when "update" then RecordHelpers.run_update("deals", rest, cli, usage_text: USAGE_TEXT)
        when "move" then move(rest, cli)
        when "win" then win(rest, cli)
        when "lose" then lose(rest, cli)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown deals subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def list(args, cli)
        contacts_by_id = nil
        stages_by_id = nil
        RecordHelpers.run_list("deals", args, cli, usage_text: USAGE_TEXT) do |row|
          contacts_by_id ||= Contact.pluck(:id, :first_name, :last_name).to_h { |id, fn, ln| [ id, [ fn, ln ].compact_blank.join(" ") ] }
          stages_by_id ||= Stage.pluck(:id, :name).to_h
          state = row[:status] == "open" ? stages_by_id[row[:stage_id]] : row[:status]
          [ row[:id], row[:name], contacts_by_id[row[:contact_id]], state, row[:value] ].join("\t")
        end
      end

      def move(args, cli)
        opts = { stage: nil, json: false, as: ENV["RAPPORT_USER"], agent: nil }
        parser = OptionParser.new do |o|
          o.on("--stage KEY") { |v| opts[:stage] = v }
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--agent NAME") { |v| opts[:agent] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("deal id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1
        return cli.usage_error("--stage is required", text: USAGE_TEXT) if opts[:stage].to_s.strip.empty?

        RecordHelpers.with_records(cli) do
          deal = Rapport::Records.move_deal(args.first, stage: opts[:stage], actor: opts[:as], agent_name: opts[:agent])
          RecordHelpers.render_record(deal, cli, json: opts[:json])
          OK
        end
      end

      def win(args, cli)
        opts = { json: false, as: ENV["RAPPORT_USER"], agent: nil }
        parser = OptionParser.new do |o|
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--agent NAME") { |v| opts[:agent] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("deal id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1

        RecordHelpers.with_records(cli) do
          deal = Rapport::Records.win_deal(args.first, actor: opts[:as], agent_name: opts[:agent])
          RecordHelpers.render_record(deal, cli, json: opts[:json])
          OK
        end
      end

      def lose(args, cli)
        opts = { reason: nil, json: false, as: ENV["RAPPORT_USER"], agent: nil }
        parser = OptionParser.new do |o|
          o.on("--reason TEXT") { |v| opts[:reason] = v }
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--agent NAME") { |v| opts[:agent] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("deal id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1
        return cli.usage_error("--reason is required", text: USAGE_TEXT) if opts[:reason].nil?

        RecordHelpers.with_records(cli) do
          deal = Rapport::Records.lose_deal(args.first, reason: opts[:reason], actor: opts[:as], agent_name: opts[:agent])
          RecordHelpers.render_record(deal, cli, json: opts[:json])
          OK
        end
      end
    end
  end
end

Rapport::CLI.command "deals", "Manage deals (list, show, create, update, move, win, lose)", usage: Rapport::CLI::DealsCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::DealsCommand.call(args, cli)
end
