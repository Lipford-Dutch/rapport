module Rapport
  class CLI
    module UserCommand
      USAGE_TEXT = <<~TEXT.chomp
        Usage:
          bin/rapport user add --name <name> --email <email> [--role owner|member]
          bin/rapport user list [--json]
          bin/rapport user passwd <email>
          bin/rapport user role <email> owner|member
          bin/rapport user deactivate <email>
          bin/rapport user reactivate <email>

        Passwords are read from stdin or an interactive prompt, never from arguments.
        The first account is an owner unless --role says otherwise; later ones
        are members. There is always one active owner: the last one cannot be
        made a member or deactivated. Deactivating ends the member's sessions
        and revokes their API tokens.
      TEXT

      module_function

      def call(args, cli)
        subcommand, *rest = args
        case subcommand
        when "add"    then add(rest, cli)
        when "list"   then list(rest, cli)
        when "passwd" then passwd(rest, cli)
        when "role" then UserStatusCommands.role(rest, cli, USAGE_TEXT)
        when "deactivate" then UserStatusCommands.deactivate(rest, cli, USAGE_TEXT)
        when "reactivate" then UserStatusCommands.reactivate(rest, cli, USAGE_TEXT)
        when nil, "-h", "--help"
          cli.usage_error(nil, text: USAGE_TEXT)
        else
          cli.usage_error("unknown user subcommand: #{subcommand}", text: USAGE_TEXT)
        end
      end

      def add(args, cli)
        return cli.usage_error("passwords cannot be passed as arguments; use stdin or a prompt", text: USAGE_TEXT) if password_flag?(args)

        options = {}
        parser = OptionParser.new do |o|
          o.on("--name NAME") { |v| options[:name] = v }
          o.on("--email EMAIL") { |v| options[:email_address] = v }
          o.on("--role ROLE") { |v| options[:role] = v }
          o.on("-h", "--help") { return cli.show_help(USAGE_TEXT) }
        end

        begin
          parser.parse!(args)
        rescue OptionParser::ParseError => e
          return cli.usage_error(e.message, text: USAGE_TEXT)
        end

        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: USAGE_TEXT) if args.any?
        return cli.usage_error("--name and --email are required", text: USAGE_TEXT) if options[:name].nil? || options[:email_address].nil?

        password = cli.read_password("Password: ")
        cli.boot_rails

        options[:role] ||= User.exists? ? "member" : "owner"
        user = User.new(options.merge(password: password))
        if user.save
          cli.out.puts "Created #{user.role} #{user.email_address} (id=#{user.id})"
          OK
        else
          user.errors.full_messages.each { |msg| cli.err.puts "rapport: #{msg}" }
          INVALID
        end
      end

      def list(args, cli)
        json = false
        parser = OptionParser.new do |o|
          o.on("--json") { json = true }
          o.on("-h", "--help") { return cli.show_help(USAGE_TEXT) }
        end

        begin
          parser.parse!(args)
        rescue OptionParser::ParseError => e
          return cli.usage_error(e.message, text: USAGE_TEXT)
        end

        return cli.usage_error("unexpected arguments: #{args.join(' ')}", text: USAGE_TEXT) if args.any?

        cli.boot_rails
        users = User.ordered

        if json
          rows = users.map do |u|
            {
              id: u.id,
              name: u.name,
              email_address: u.email_address,
              role: u.role,
              deactivated_at: u.deactivated_at&.utc&.iso8601,
              created_at: u.created_at.utc.iso8601,
              updated_at: u.updated_at.utc.iso8601
            }
          end
          cli.out.puts JSON.pretty_generate(rows)
        else
          users.each do |u|
            status = u.active? ? "active" : "deactivated"
            cli.out.puts "#{u.id}\t#{u.email_address}\t#{u.name}\t#{u.role}\t#{status}"
          end
        end
        OK
      end

      def passwd(args, cli)
        return cli.usage_error("passwords cannot be passed as arguments; use stdin or a prompt", text: USAGE_TEXT) if password_flag?(args)
        return cli.usage_error("email is required", text: USAGE_TEXT) unless args.size == 1

        email = args.first.strip.downcase
        cli.boot_rails

        user = User.find_by(email_address: email)
        unless user
          cli.err.puts "rapport: user not found: #{email}"
          return NOT_FOUND
        end

        password = cli.read_password("New password: ")
        if user.reset_password(password: password)
          cli.out.puts "Updated password for #{user.email_address}"
          OK
        else
          user.errors.full_messages.each { |msg| cli.err.puts "rapport: #{msg}" }
          INVALID
        end
      end

      def password_flag?(args)
        args.any? { |a| a == "-p" || a == "--password" || a.start_with?("--password=") }
      end
    end
  end
end

Rapport::CLI.command "user", "Manage user accounts (add, list, passwd, role, deactivate, reactivate)", usage: Rapport::CLI::UserCommand::USAGE_TEXT, local_only: true do |args, cli|
  Rapport::CLI::UserCommand.call(args, cli)
end
