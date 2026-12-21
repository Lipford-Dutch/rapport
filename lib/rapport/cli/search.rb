module Rapport
  class CLI
    module SearchCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport search <query> [--json] [--limit N]
          bin/rapport search --rebuild

        Searches contacts, companies, deals, activities and tasks, best match first.
        Archived records are included and marked. --rebuild refills the index
        from the records.
      TEXT

      module_function

      def call(args, cli)
        json = false
        rebuild = false
        limit = 50
        parser = OptionParser.new do |o|
          o.on("--json") { json = true }
          o.on("--rebuild") { rebuild = true }
          o.on("--limit N", Integer) { |n| limit = n }
          o.on("-h", "--help") { return cli.show_help(USAGE_TEXT) }
        end

        begin
          parser.parse!(args)
        rescue OptionParser::ParseError => e
          return cli.usage_error(e.message, text: USAGE_TEXT)
        end

        return rebuild_index(cli) if rebuild && args.empty?
        return cli.usage_error("give one query (quote it if it has spaces)", text: USAGE_TEXT) unless args.size == 1
        return cli.usage_error("the query is empty", text: USAGE_TEXT) if args.first.strip.empty?
        return cli.usage_error("--limit must be between 1 and 500", text: USAGE_TEXT) unless (1..500).cover?(limit)

        if cli.remote?
          body = cli.remote_client.get("/api/v1/search", query: { q: args.first, limit: limit })
          rows = Array(body["data"])
          if json
            cli.out.puts JSON.pretty_generate(rows)
          else
            rows.each do |r|
              title = r["archived"] ? "#{r['title']} (archived)" : r["title"]
              snippet = r["snippet"].to_s.tr("\n\t", "  ")
              cli.out.puts [ r["record_type"], r["record_id"], title, snippet, r["path"] ].compact.join("\t")
            end
          end
          return OK
        end

        cli.boot_rails
        Rapport::Search.ensure_built!
        results = Rapport::Search.query(args.first, limit: limit)
        json ? cli.out.puts(JSON.pretty_generate(results.map(&:to_cli_hash))) : print_text(results, cli)
        OK
      end

      def rebuild_index(cli)
        cli.boot_rails
        count = Rapport::Search.rebuild!
        cli.out.puts "Indexed #{count} records."
        OK
      end

      def print_text(results, cli)
        results.each do |r|
          title = r.archived ? "#{r.title} (archived)" : r.title
          cli.out.puts [ r.record_type, r.record_id, title, r.plain_snippet.tr("\n\t", "  "), (r.task_path if r.record.is_a?(Task)) ].compact.join("\t")
        end
      end
    end
  end
end

Rapport::CLI.command "search", "Search records (search <query>, --rebuild)", usage: Rapport::CLI::SearchCommand::USAGE_TEXT do |args, cli|
  Rapport::CLI::SearchCommand.call(args, cli)
end
