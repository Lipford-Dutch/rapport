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
          bin/rapport deals advance <id> [--as EMAIL] [--agent NAME] [--json]
          bin/rapport deals win <id> [--as EMAIL] [--agent NAME] [--json]
          bin/rapport deals lose <id> --reason <text> [--as EMAIL] [--agent NAME] [--json]
          bin/rapport deals reopen <id> [--as EMAIL] [--agent NAME] [--json]
          bin/rapport deals erase <id> --confirm "DELETE <name>" --as OWNER_EMAIL [--json]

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
        when "advance" then simple_action(:advance, rest, cli)
        when "win" then simple_action(:win, rest, cli)
        when "lose" then lose(rest, cli)
        when "reopen" then simple_action(:reopen, rest, cli)
        when "erase" then RecordHelpers.run_erase("deals", rest, cli, usage_text: USAGE_TEXT)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown deals subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def list(args, cli)
        contacts_by_id = nil
        stages_by_id = nil
        remote = cli.remote?
        RecordHelpers.run_list("deals", args, cli, usage_text: USAGE_TEXT) do |row|
          if remote
            contact_label = row[:contact_id] ? "contact##{row[:contact_id]}" : ""
            state = row[:status] == "open" ? (row[:stage_key] || row[:stage_id]) : row[:status]
          else
            contacts_by_id ||= Contact.pluck(:id, :first_name, :last_name).to_h { |id, fn, ln| [ id, [ fn, ln ].compact_blank.join(" ") ] }
            stages_by_id ||= Stage.pluck(:id, :name).to_h
            contact_label = contacts_by_id[row[:contact_id]]
            state = row[:status] == "open" ? stages_by_id[row[:stage_id]] : row[:status]
          end
          [ row[:id], row[:name], contact_label, state, row[:value] ].join("\t")
        end
      end

      def move(args, cli)
        opts = { stage: nil, json: false, as: cli.env["RAPPORT_USER"], agent: nil }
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

        if cli.remote?
          body = cli.remote_client.post("/api/v1/deals/#{args.first}/move", body: { stage: opts[:stage] })
          RecordHelpers.render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          deal = Rapport::Records.move_deal(args.first, stage: opts[:stage], actor: opts[:as], agent_name: opts[:agent])
          RecordHelpers.render_record(deal, cli, json: opts[:json])
          OK
        end
      end

      def simple_action(action, args, cli)
        opts = { json: false, as: cli.env["RAPPORT_USER"], agent: nil }
        parser = OptionParser.new do |o|
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--agent NAME") { |v| opts[:agent] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, USAGE_TEXT)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("deal id is required", text: USAGE_TEXT) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: USAGE_TEXT) if args.length > 1

        if cli.remote?
          body = cli.remote_client.post("/api/v1/deals/#{args.first}/#{action}", body: {})
          RecordHelpers.render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          deal = Rapport::Records.public_send(:"#{action}_deal", args.first, actor: opts[:as], agent_name: opts[:agent])
          RecordHelpers.render_record(deal, cli, json: opts[:json])
          OK
        end
      end

      def lose(args, cli)
        opts = { reason: nil, json: false, as: cli.env["RAPPORT_USER"], agent: nil }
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

        if cli.remote?
          body = cli.remote_client.post("/api/v1/deals/#{args.first}/lose", body: { reason: opts[:reason] })
          RecordHelpers.render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        RecordHelpers.with_records(cli) do
          deal = Rapport::Records.lose_deal(args.first, reason: opts[:reason], actor: opts[:as], agent_name: opts[:agent])
          RecordHelpers.render_record(deal, cli, json: opts[:json])
          OK
        end
      end
    end
  end
end

Rapport::CLI.command "deals", "Manage deals (list, show, create, update, move, advance, win, lose, reopen, erase)", usage: Rapport::CLI::DealsCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::DealsCommand.call(args, cli)
end
