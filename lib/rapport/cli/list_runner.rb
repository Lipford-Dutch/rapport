module Rapport
  class CLI
    # `<type> list` for every record type, local and remote alike: --limit is
    # checked, a list that stopped at its limit says how to get the next page,
    # and --all lists every record (archived ones too) page after page.
    module ListRunner
      DEFAULT_LIMIT = 50
      MAX_LIMIT = 200 # Rapport::Records::MAX_LIMIT, without booting Rails

      Page = Struct.new(:rows, :notes, :has_more, :next_cursor)

      module_function

      def run(type, args, cli, usage_text:, &formatter)
        opts = parse(type, args, cli, usage_text)
        return opts if opts.is_a?(Integer)

        RecordHelpers.with_records_or_remote(cli) do
          names = ListNames.for(cli)
          limit = opts[:limit] || (opts[:all] ? MAX_LIMIT : DEFAULT_LIMIT)
          offset = opts[:offset]
          cursor = nil
          rows = []
          loop do
            page = fetch(type, opts, cli, limit: limit, offset: offset, cursor: cursor)
            page.notes.each { |note| cli.err.puts "note: #{note}" } if rows.empty?
            rows.concat(page.rows)
            page.rows.each { |row| cli.out.puts formatter.call(row, names) } unless opts[:json]
            offset += limit
            cursor = page.next_cursor
            break unless page.has_more
            unless opts[:all]
              cli.err.puts "note: there are more; run again with --offset #{offset} for the next #{limit}, or --all for every record"
              break
            end
          end
          cli.out.puts JSON.pretty_generate(rows) if opts[:json]
          OK
        end
      end

      def parse(type, args, cli, usage_text)
        opts = { json: false, all: false, limit: nil, offset: 0, subject_type: nil, subject_id: nil, view: nil,
                 pipeline: nil, as: cli.env["RAPPORT_USER"] }
        parser = OptionParser.new do |o|
          o.on("--json") { opts[:json] = true }
          o.on("--all") { opts[:all] = true }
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

        parsed = RecordHelpers.parse_args(parser, args, cli, usage_text)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: usage_text) if args.any?
        if opts[:limit] && !(1..MAX_LIMIT).cover?(opts[:limit])
          return cli.usage_error("--limit must be between 1 and #{MAX_LIMIT}", text: usage_text)
        end
        return cli.usage_error("--offset must be 0 or more", text: usage_text) if opts[:offset].negative?

        opts
      end

      def fetch(type, opts, cli, limit:, offset:, cursor:)
        return fetch_local(type, opts, limit: limit, offset: offset) unless cli.remote?

        query = { include_all: opts[:all], limit: limit, view: opts[:view], pipeline: opts[:pipeline],
                  subject_type: opts[:subject_type], subject_id: opts[:subject_id] }
        # A later page follows the server's cursor; the first honours --offset.
        if cursor
          query[:cursor] = cursor
        elsif offset.positive?
          query[:offset] = offset
        end
        body = cli.remote_client.get("/api/v1/#{type}", query: query)
        pagination = body["pagination"] || {}
        Page.new(Array(body["data"]).map { |r| RecordHelpers.symbolize_keys(r) }, Array(body["notes"]),
          pagination["has_more"] == true, pagination["next_cursor"])
      end

      def fetch_local(type, opts, limit:, offset:)
        result = Rapport::Records.list_result(
          type, include_all: opts[:all], limit: limit, offset: offset,
          subject_type: opts[:subject_type], subject_id: opts[:subject_id], view: opts[:view],
          pipeline: opts[:pipeline], actor: (opts[:as].presence if opts[:view])
        )
        Page.new(result.rows, result.notes, result.has_more, nil)
      end
    end
  end
end
