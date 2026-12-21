require "time"

module Rapport
  class CLI
    module TokenCommand
      USAGE = <<~TEXT
        Usage:
          bin/rapport token create --user <email> --name <name> [--agent <label>] [--read-only] [--expires <ISO8601|Nd>] [--json]
          bin/rapport token list [--user <email>] [--all] [--json]
          bin/rapport token revoke <id> [--json]
      TEXT

      module_function

      def run(args, cli)
        action = args.shift
        case action
        when "create" then create(args, cli)
        when "list" then list(args, cli)
        when "revoke" then revoke(args, cli)
        else
          cli.usage_error(action ? "unknown token subcommand: #{action}" : "missing token subcommand", text: USAGE)
        end
      end

      def create(args, cli)
        options = { access_level: "read_write", json: false }
        parser = OptionParser.new do |o|
          o.on("--user EMAIL", "Active member email") { |v| options[:user] = v }
          o.on("--name NAME", "Token label") { |v| options[:name] = v }
          o.on("--agent LABEL", "Optional agent label for activity attribution") { |v| options[:agent] = v }
          o.on("--read-only", "Create a read-only token") { options[:access_level] = "read_only" }
          o.on("--expires VALUE", "Expiration ISO 8601 timestamp or relative days like 30d") { |v| options[:expires] = v }
          o.on("--json", "Output JSON") { options[:json] = true }
        end

        begin
          parser.parse!(args)
        rescue OptionParser::ParseError => e
          return cli.usage_error(e.message, text: USAGE)
        end

        return cli.usage_error("--user and --name are required", text: USAGE) if options[:user].to_s.strip.empty? || options[:name].to_s.strip.empty?

        cli.boot_rails
        expires_at = parse_expiry(options[:expires])

        user = User.find_by(email_address: options[:user].to_s.strip.downcase)
        unless user
          cli.err.puts "rapport: user not found: #{options[:user]}"
          return CLI::NOT_FOUND
        end

        token = ApiToken.generate_for!(
          user: user,
          name: options[:name],
          agent_label: options[:agent],
          access_level: options[:access_level],
          expires_at: expires_at
        )

        if options[:json]
          cli.out.puts JSON.pretty_generate(token.to_cli_hash(include_plaintext: true))
        else
          cli.out.puts "Created token ##{token.id} (#{token.name}) for #{user.email_address} [#{token.access_level}]"
          cli.out.puts "Token (shown once): #{token.plaintext_token}"
        end
        CLI::OK
      rescue ArgumentError => e
        cli.err.puts "rapport: #{e.message}"
        CLI::INVALID
      rescue ActiveRecord::RecordInvalid => e
        cli.err.puts "rapport: #{e.record.errors.full_messages.join('; ')}"
        CLI::INVALID
      end

      def list(args, cli)
        options = { all: false, json: false }
        parser = OptionParser.new do |o|
          o.on("--user EMAIL", "Filter by user email") { |v| options[:user] = v }
          o.on("--all", "Include revoked and expired tokens") { options[:all] = true }
          o.on("--json", "Output JSON") { options[:json] = true }
        end

        begin
          parser.parse!(args)
        rescue OptionParser::ParseError => e
          return cli.usage_error(e.message, text: USAGE)
        end

        cli.boot_rails

        scope = ApiToken.includes(:user).ordered
        scope = scope.active unless options[:all]
        if options[:user].present?
          user = User.find_by(email_address: options[:user].to_s.strip.downcase)
          unless user
            cli.err.puts "rapport: user not found: #{options[:user]}"
            return CLI::NOT_FOUND
          end
          scope = scope.where(user_id: user.id)
        end

        tokens = scope.to_a
        if options[:json]
          cli.out.puts JSON.pretty_generate(tokens.map(&:to_cli_hash))
        elsif tokens.empty?
          cli.out.puts "No API tokens found."
        else
          tokens.each do |t|
            status = t.revoked? ? "revoked" : (t.expired? ? "expired" : "active")
            agent = t.agent_label.present? ? " agent=#{t.agent_label}" : ""
            cli.out.puts "##{t.id}\t#{t.prefix}...\t#{t.user.email_address}\t#{t.access_level}\t#{status}\t#{t.name}#{agent}"
          end
        end
        CLI::OK
      end

      def revoke(args, cli)
        options = { json: false }
        parser = OptionParser.new do |o|
          o.on("--json", "Output JSON") { options[:json] = true }
        end

        begin
          parser.parse!(args)
        rescue OptionParser::ParseError => e
          return cli.usage_error(e.message, text: USAGE)
        end

        raw_id = args.shift
        return cli.usage_error("token id is required", text: USAGE) if raw_id.to_s.strip.empty?

        cli.boot_rails

        id = Rapport::Records::Attributes.parse_id(raw_id)
        token = id && ApiToken.includes(:user).find_by(id: id)
        unless token
          cli.err.puts "rapport: token ##{raw_id} not found"
          return CLI::NOT_FOUND
        end

        token.revoke!
        if options[:json]
          cli.out.puts JSON.pretty_generate(token.to_cli_hash)
        else
          cli.out.puts "Revoked token ##{token.id} (#{token.name})"
        end
        CLI::OK
      end

      # 30d, a date (the start of that day in the app's time zone) or an ISO
      # 8601 time; never a time already past.
      def parse_expiry(raw)
        return nil if raw.nil? || raw.to_s.strip.empty?

        text = raw.to_s.strip
        expires_at = begin
          if (m = text.match(/\A(\d+)d\z/i))
            raise ArgumentError, "expires must be a positive number of days" unless m[1].to_i.positive?

            Time.current + m[1].to_i.days
          elsif text.match?(/\A\d{4}-\d{2}-\d{2}\z/)
            Date.iso8601(text).in_time_zone
          else
            Time.iso8601(text)
          end
        rescue ArgumentError, Date::Error
          raise ArgumentError, "invalid --expires value '#{raw}' (use a date such as 2027-01-01, an ISO 8601 time or Nd such as 30d)"
        end
        raise ArgumentError, "--expires #{raw} is in the past; give a later date" unless expires_at > Time.current

        expires_at
      end
    end

    command("token", "Create, list, and revoke API & agent tokens", usage: TokenCommand::USAGE, local_only: true) do |args, cli|
      TokenCommand.run(args, cli)
    end
  end
end
