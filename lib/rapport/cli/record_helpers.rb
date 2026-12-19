module Rapport
  class CLI
    # Shared option parsing, rendering, and error mapping for record CLI commands.
    module RecordHelpers
      module_function

      def run_list(type, args, cli, usage_text:, &formatter)
        opts = { json: false, include_all: false, limit: nil, offset: 0, subject_type: nil, subject_id: nil, view: nil,
                 pipeline: nil, as: cli.env["RAPPORT_USER"] }
        parser = OptionParser.new do |o|
          o.on("--json") { opts[:json] = true }
          o.on("--all") { opts[:include_all] = true }
          o.on("--limit N", Integer) { |v| opts[:limit] = v }
          o.on("--offset N", Integer) { |v| opts[:offset] = v }
          if %w[contacts companies deals].include?(type)
            o.on("--view KEY") { |v| opts[:view] = v }
            o.on("--as EMAIL") { |v| opts[:as] = v }
          end
          o.on("--pipeline KEY") { |v| opts[:pipeline] = v } if type == "deals"
          if type == "activities"
            o.on("--subject-type TYPE") { |v| opts[:subject_type] = v }
            o.on("--subject-id ID") { |v| opts[:subject_id] = v }
          end
        end

        parsed = parse_args(parser, args, cli, usage_text)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: usage_text) if args.any?

        if cli.remote?
          query = {
            include_all: opts[:include_all],
            limit: opts[:limit],
            offset: opts[:offset].positive? ? opts[:offset] : nil,
            view: opts[:view],
            pipeline: opts[:pipeline],
            subject_type: opts[:subject_type],
            subject_id: opts[:subject_id]
          }
          body = cli.remote_client.get("/api/v1/#{type}", query: query)
          Array(body["notes"]).each { |note| cli.err.puts "note: #{note}" }
          rows = Array(body["data"]).map { |r| symbolize_keys(r) }
          if opts[:json]
            cli.out.puts JSON.pretty_generate(rows)
          else
            rows.each { |row| cli.out.puts formatter.call(row) }
          end
          return OK
        end

        with_records(cli) do
          result = Rapport::Records.list_result(
            type,
            include_all: opts[:include_all],
            limit: opts[:limit],
            offset: opts[:offset],
            subject_type: opts[:subject_type],
            subject_id: opts[:subject_id],
            view: opts[:view],
            pipeline: opts[:pipeline],
            actor: (opts[:as].presence if opts[:view])
          )
          result.notes.each { |note| cli.err.puts "note: #{note}" }
          rows = result.rows
          if opts[:json]
            cli.out.puts JSON.pretty_generate(rows)
          else
            rows.each { |row| cli.out.puts formatter.call(row) }
          end
          OK
        end
      end

      def run_show(type, args, cli, usage_text:)
        json = false
        parser = OptionParser.new { |o| o.on("--json") { json = true } }
        parsed = parse_args(parser, args, cli, usage_text)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("record id is required", text: usage_text) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: usage_text) if args.length > 1

        if cli.remote?
          body = cli.remote_client.get("/api/v1/#{type}/#{args.first}")
          render_record(body["data"] || body, cli, json: json)
          return OK
        end

        with_records(cli) do
          record = Rapport::Records.show(type, args.first)
          render_record(record, cli, json: json)
          OK
        end
      end

      def run_create(type, args, cli, usage_text:)
        opts = parse_write_options(args, cli, usage_text)
        return opts if opts.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: usage_text) if args.any?

        attrs = build_attrs(opts, cli, usage_text)
        return attrs if attrs.is_a?(Integer)

        if cli.remote?
          body = cli.remote_client.post("/api/v1/#{type}", body: attrs)
          render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        with_records(cli) do
          record = Rapport::Records.create(type, attrs, actor: opts[:as], agent_name: opts[:agent])
          render_record(record, cli, json: opts[:json])
          OK
        end
      end

      def run_update(type, args, cli, usage_text:)
        opts = parse_write_options(args, cli, usage_text)
        return opts if opts.is_a?(Integer)
        return cli.usage_error("record id is required", text: usage_text) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: usage_text) if args.length > 1

        attrs = build_attrs(opts, cli, usage_text)
        return attrs if attrs.is_a?(Integer)

        if cli.remote?
          body = cli.remote_client.patch("/api/v1/#{type}/#{args.first}", body: attrs)
          render_record(body["data"] || body, cli, json: opts[:json])
          return OK
        end

        with_records(cli) do
          record = Rapport::Records.update(type, args.first, attrs, actor: opts[:as], agent_name: opts[:agent])
          render_record(record, cli, json: opts[:json])
          OK
        end
      end

      # bin/rapport contacts|companies merge <duplicate-id> --into <survivor-id>
      def run_merge(type, args, cli, usage_text:)
        opts = { into: nil, dry_run: false, json: false, as: cli.env["RAPPORT_USER"], agent: nil }
        parser = OptionParser.new do |o|
          o.on("--into ID") { |v| opts[:into] = v }
          o.on("--dry-run") { opts[:dry_run] = true }
          o.on("--json") { opts[:json] = true }
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--agent NAME") { |v| opts[:agent] = v }
        end

        parsed = parse_args(parser, args, cli, usage_text)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("record id is required", text: usage_text) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: usage_text) if args.length > 1
        return cli.usage_error("--into is required", text: usage_text) if opts[:into].to_s.strip.empty?
        if cli.remote?
          cli.err.puts "rapport: merge runs only against the local data folder; unset RAPPORT_URL"
          return USAGE
        end

        with_records(cli) do
          result = Rapport::Records.merge(type, args.first, into: opts[:into], actor: opts[:as],
            agent_name: opts[:agent], dry_run: opts[:dry_run])
          if opts[:json]
            cli.out.puts JSON.pretty_generate(result)
          else
            render_merge(result, cli)
          end
          OK
        end
      end

      def render_merge(result, cli)
        verb = result[:dry_run] ? "Would merge" : "Merged"
        cli.out.puts "#{verb} ##{result[:merged_id]} #{result[:merged_name]} into ##{result[:survivor_id]}"
        result[:fields].each do |f|
          cli.out.puts "  #{f[:field]}: #{f[:outcome]} (kept: #{f[:kept].presence || '-'}, merged: #{f[:merged].presence || '-'})"
        end
        moved = result[:moved].select { |_k, v| v.positive? }.map { |k, v| "#{k}=#{v}" }
        cli.out.puts "  moved: #{moved.any? ? moved.join(' ') : 'nothing'}"
        cli.out.puts "  tags added: #{result[:tags_added].join(', ')}" if result[:tags_added].any?
        cli.out.puts "  (dry run: nothing was changed)" if result[:dry_run]
      end

      # bin/rapport contacts|companies|deals erase <id> --confirm "DELETE <name>" --as <owner-email>
      def run_erase(type, args, cli, usage_text:)
        opts = { confirm: nil, json: false, as: cli.env["RAPPORT_USER"], agent: nil }
        parser = OptionParser.new do |o|
          o.on("--confirm PHRASE") { |v| opts[:confirm] = v }
          o.on("--json") { opts[:json] = true }
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--agent NAME") { |v| opts[:agent] = v }
        end

        parsed = parse_args(parser, args, cli, usage_text)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("record id is required", text: usage_text) if args.empty?
        return cli.usage_error("unexpected arguments: #{args[1..].join(' ')}", text: usage_text) if args.length > 1
        return cli.usage_error("--confirm is required", text: usage_text) if opts[:confirm].to_s.strip.empty?
        if cli.remote?
          cli.err.puts "rapport: erase runs only against the local data folder; unset RAPPORT_URL"
          return USAGE
        end

        with_records(cli) do
          result = Rapport::Records.erase(type, args.first, confirm: opts[:confirm], actor: opts[:as],
            agent_name: opts[:agent])
          if opts[:json]
            cli.out.puts JSON.pretty_generate(result)
          else
            render_erase(result, cli)
          end
          OK
        end
      end

      def render_erase(result, cli)
        cli.out.puts "Erased #{result[:record_type]} ##{result[:id]}"
        unlinked = result[:unlinked].select { |_k, v| v.positive? }.map { |k, v| "#{k}=#{v}" }
        deleted = result[:deleted].select { |_k, v| v.positive? }.map { |k, v| "#{k}=#{v}" }
        cli.out.puts "  unlinked: #{unlinked.join(' ')}" if unlinked.any?
        cli.out.puts "  deleted: #{deleted.any? ? deleted.join(' ') : 'nothing attached'}"
      end

      def symbolize_keys(hash)
        return hash unless hash.is_a?(Hash)

        hash.each_with_object({}) { |(k, v), acc| acc[k.to_sym] = v }
      end

      def parse_write_options(args, cli, usage_text)
        opts = { json: false, json_input: false, sets: [], as: cli.env["RAPPORT_USER"], agent: nil }
        parser = OptionParser.new do |o|
          o.on("--json") { opts[:json] = true }
          o.on("--json-input") { opts[:json_input] = true }
          o.on("--set PAIR") { |v| opts[:sets] << v }
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--agent NAME") { |v| opts[:agent] = v }
        end

        parsed = parse_args(parser, args, cli, usage_text)
        return parsed if parsed.is_a?(Integer)

        opts
      end

      def build_attrs(opts, cli, usage_text)
        attrs = {}
        if opts[:json_input]
          raw = cli.input.read.to_s
          parsed = JSON.parse(raw)
          unless parsed.is_a?(Hash)
            return cli.usage_error("--json-input must be a JSON object", text: usage_text)
          end
          attrs = parsed.transform_keys(&:to_s)
        end

        opts[:sets].each do |pair|
          unless pair.include?("=")
            return cli.usage_error("invalid --set value (expected key=value): #{pair}", text: usage_text)
          end
          key, value = pair.split("=", 2)
          if key.start_with?("custom.")
            custom_key = key.delete_prefix("custom.")
            attrs["custom"] = (attrs["custom"].is_a?(Hash) ? attrs["custom"].dup : {})
            attrs["custom"][custom_key] = value
          else
            attrs[key] = value
          end
        end

        attrs
      rescue JSON::ParserError => e
        cli.usage_error("invalid JSON on stdin: #{e.message}", text: usage_text)
      end

      def render_record(record, cli, json:)
        if json
          cli.out.puts JSON.pretty_generate(record)
        else
          record.each do |key, value|
            formatted = value.is_a?(Hash) || value.is_a?(Array) ? JSON.generate(value) : value
            cli.out.puts "#{key}: #{formatted}"
          end
        end
      end

      def with_records(cli)
        cli.boot_rails
        begin
          yield
        rescue Rapport::Records::MissingActor => e
          cli.err.puts "rapport: #{e.message}"
          USAGE
        rescue Rapport::Records::NotFound => e
          cli.err.puts "rapport: #{e.message}"
          NOT_FOUND
        rescue Rapport::Records::ValidationError => e
          e.messages.each { |msg| cli.err.puts "rapport: #{msg}" }
          INVALID
        end
      end

      def parse_args(parser, args, cli, usage_text)
        help = false
        parser.on("-h", "--help") { help = true }
        parser.parse!(args)
        return cli.show_help(usage_text) if help

        true
      rescue OptionParser::ParseError => e
        cli.usage_error(e.message, text: usage_text)
      end
    end
  end
end
