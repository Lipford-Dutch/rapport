module Rapport
  class CLI
    # Local and remote mode. After `login` (or with RAPPORT_URL and a token)
    # record commands go to the server; commands that only work on the local
    # data folder refuse rather than quietly touch local data. RAPPORT_LOCAL=1
    # runs them locally and says which folder.
    module LocalMode
      module_function

      # nil to go ahead, or the exit code of a refusal.
      def check(name, cli)
        if cli.cli_config.local_forced?
          # The desktop app shows what a failed backup says on standard error.
          (name == "backup" ? cli.out : cli.err).puts "rapport: using the local data folder #{Rapport::DataDir.path}"
          return nil
        end
        cfg = begin
          cli.remote_config
        rescue Config::OriginMismatchError
          { url: cli.env["RAPPORT_URL"].to_s.strip }
        end
        return nil unless cfg

        cli.err.puts "rapport: #{name} works on the local data folder, and this command line is set to use " \
          "#{cfg[:url]} (#{source(cli, cfg)}). #{way_out(cli)}"
        USAGE
      end

      # Where remote mode comes from, for the messages that refuse.
      def source(cli, cfg)
        cli.env["RAPPORT_URL"].to_s.strip.empty? ? "saved profile \"#{cfg[:profile]}\"" : "RAPPORT_URL"
      end

      def way_out(cli)
        stop = cli.env["RAPPORT_URL"].to_s.strip.empty? ? "bin/rapport logout" : "unset RAPPORT_URL"
        "Run it with RAPPORT_LOCAL=1 to use the local data folder, or #{stop} to stop using the server."
      end

      # The refusal for a record command that has no remote form (merge, erase).
      def refuse_remote(what, cli)
        cfg = cli.remote_config
        cli.err.puts "rapport: #{what} runs only against the local data folder, and this command line is set to use " \
          "#{cfg[:url]} (#{source(cli, cfg)}). #{way_out(cli)}"
        USAGE
      end
    end
  end
end
