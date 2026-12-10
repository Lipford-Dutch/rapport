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
