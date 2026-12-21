module Rapport
  class CLI
    module AuthCommands
      LOGIN_USAGE = <<~TEXT.chomp
        Usage:
          bin/rapport login --url <https://crm.example.com> [--token <rap_...>] [--profile <name>] [--json]

        Verifies an API token against GET /api/v1/me and saves it to ~/.config/rapport/config.toml.
        If --token is omitted, reads the token from stdin or prompts interactively.
      TEXT

      LOGOUT_USAGE = <<~TEXT.chomp
        Usage:
          bin/rapport logout [--profile <name>] [--json]

        Removes a saved remote profile from ~/.config/rapport/config.toml.
      TEXT

      WHOAMI_USAGE = <<~TEXT.chomp
        Usage:
          bin/rapport whoami [--as EMAIL] [--json]

        Shows the authenticated remote user and token (or local user when running locally).
      TEXT

      module_function

      def login(args, cli)
        opts = { url: cli.env["RAPPORT_URL"], token: cli.env["RAPPORT_TOKEN"], profile: nil, json: false }
        parser = OptionParser.new do |o|
          o.on("--url URL") { |v| opts[:url] = v }
          o.on("--token TOKEN") { |v| opts[:token] = v }
          o.on("--profile NAME") { |v| opts[:profile] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, LOGIN_USAGE)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: LOGIN_USAGE) if args.any?

        url = opts[:url].to_s.strip
        return cli.usage_error("--url is required", text: LOGIN_USAGE) if url.empty?
        unless Config.normalize_origin(url)
          return cli.usage_error("invalid URL (must start with http:// or https://): #{url}", text: LOGIN_USAGE)
        end

        token = opts[:token].to_s.strip
        token = cli.read_password("API token: ").strip if token.empty?
        return cli.usage_error("API token is required", text: LOGIN_USAGE) if token.empty?

        warn_plain_http(url, cli)
        client = RemoteClient.new(base_url: url, token: token)
        me = client.get("/api/v1/me")
        email = me.is_a?(Hash) && me["user"].is_a?(Hash) ? me["user"]["email_address"].to_s : ""
        unless email.include?("@")
          cli.err.puts "rapport: #{url} answered, but not as a rapport server (no member email from /api/v1/me); nothing was saved"
          return ERROR
        end

        profile_name = opts[:profile] || cli.cli_config.active_profile_name
        cli.cli_config.save_profile(profile_name, url: url, token: token)

        result = {
          profile: profile_name,
          url: url.sub(%r{/+\z}, ""),
          config_path: cli.cli_config.path,
          user: me["user"],
          token: me["token"]
        }

        if opts[:json]
          cli.out.puts JSON.pretty_generate(result)
        else
          user = me["user"] || {}
          cli.out.puts "Logged in as #{user['name']} (#{user['email_address']}) on #{result[:url]} [profile: #{profile_name}]"
        end
        OK
      end

      LOOPBACK = /\A(localhost|127\.\d+\.\d+\.\d+|\[?::1\]?)\z/i

      # The token would cross the network in the clear.
      def warn_plain_http(url, cli)
        uri = URI.parse(url)
        return unless uri.scheme == "http" && !LOOPBACK.match?(uri.host.to_s)

        cli.err.puts "rapport: warning: #{uri.host} is plain http, so the token is sent unencrypted; use https"
      rescue URI::InvalidURIError
        nil
      end

      def logout(args, cli)
        opts = { profile: nil, json: false }
        parser = OptionParser.new do |o|
          o.on("--profile NAME") { |v| opts[:profile] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, LOGOUT_USAGE)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: LOGOUT_USAGE) if args.any?

        profile_name = opts[:profile] || cli.cli_config.active_profile_name
        removed = cli.cli_config.delete_profile(profile_name)

        if opts[:json]
          cli.out.puts JSON.pretty_generate({ profile: profile_name, removed: removed })
        elsif removed
          cli.out.puts "Removed profile \"#{profile_name}\" from #{cli.cli_config.path}."
        else
          cli.out.puts "No saved profile named \"#{profile_name}\"."
        end
        OK
      end

      def whoami(args, cli)
        opts = { as: cli.env["RAPPORT_USER"], json: false }
        parser = OptionParser.new do |o|
          o.on("--as EMAIL") { |v| opts[:as] = v }
          o.on("--json") { opts[:json] = true }
        end

        parsed = RecordHelpers.parse_args(parser, args, cli, WHOAMI_USAGE)
        return parsed if parsed.is_a?(Integer)
        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: WHOAMI_USAGE) if args.any?

        if cli.remote?
          cfg = cli.remote_config
          me = cli.remote_client.get("/api/v1/me")
          payload = me.merge("mode" => "remote", "profile" => cfg[:profile], "url" => cfg[:url])
          if opts[:json]
            cli.out.puts JSON.pretty_generate(payload)
          else
            user = me["user"] || {}
            tok = me["token"] || {}
            cli.out.puts "#{user['name']} <#{user['email_address']}> (#{user['role']})"
            cli.out.puts "remote: #{cfg[:url]} (profile: #{cfg[:profile]}, access: #{tok['access_level']})"
          end
          return OK
        end

        RecordHelpers.with_records(cli) do
          if opts[:as].to_s.strip.empty?
            payload = { mode: "local", user: nil, version: Rapport::VERSION }
            if opts[:json]
              cli.out.puts JSON.pretty_generate(payload)
            else
              cli.out.puts "local mode (no --as / RAPPORT_USER set; rapport v#{Rapport::VERSION})"
            end
          else
            user = Rapport::Records.resolve_user(opts[:as])
            payload = {
              mode: "local",
              user: { id: user.id, name: user.name, email_address: user.email_address, role: user.role },
              version: Rapport::VERSION
            }
            if opts[:json]
              cli.out.puts JSON.pretty_generate(payload)
            else
              cli.out.puts "#{user.name} <#{user.email_address}> (#{user.role}) [local]"
            end
          end
          OK
        end
      end
    end
  end
end

Rapport::CLI.command "login", "Save a remote API token to ~/.config/rapport/config.toml", usage: Rapport::CLI::AuthCommands::LOGIN_USAGE do |args, cli|
  Rapport::CLI::AuthCommands.login(args, cli)
end

Rapport::CLI.command "logout", "Remove a saved remote profile", usage: Rapport::CLI::AuthCommands::LOGOUT_USAGE do |args, cli|
  Rapport::CLI::AuthCommands.logout(args, cli)
end

Rapport::CLI.command "whoami", "Show the active remote or local user", usage: Rapport::CLI::AuthCommands::WHOAMI_USAGE do |args, cli|
  Rapport::CLI::AuthCommands.whoami(args, cli)
end
