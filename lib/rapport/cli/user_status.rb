module Rapport
  class CLI
    # bin/rapport user role|deactivate|reactivate, through the User model's
    # own rules, as the Users page applies them: never the last active owner.
    module UserStatusCommands
      module_function

      def role(args, cli, usage)
        return cli.usage_error("give an email and owner or member", text: usage) unless args.size == 2
        return cli.usage_error("role must be owner or member", text: usage) unless %w[owner member].include?(args.last)

        change(args.first, cli) do |user|
          args.last == "owner" ? user.promote! : user.demote!
          "#{user.email_address} is now #{user.owner? ? 'an owner' : 'a member'}"
        end
      end

      def deactivate(args, cli, usage)
        return cli.usage_error("email is required", text: usage) unless args.size == 1

        change(args.first, cli) do |user|
          user.deactivate!
          "Deactivated #{user.email_address}; their sessions ended and their API tokens were revoked"
        end
      end

      def reactivate(args, cli, usage)
        return cli.usage_error("email is required", text: usage) unless args.size == 1

        change(args.first, cli) do |user|
          user.reactivate!
          "Reactivated #{user.email_address}"
        end
      end

      def change(email, cli)
        cli.boot_rails
        user = User.find_by(email_address: email.to_s.strip.downcase)
        unless user
          cli.err.puts "rapport: user not found: #{email}"
          return NOT_FOUND
        end

        cli.out.puts yield(user)
        OK
      rescue ActiveRecord::RecordInvalid => e
        e.record.errors.full_messages.each { |msg| cli.err.puts "rapport: #{msg}" }
        INVALID
      end
    end
  end
end
