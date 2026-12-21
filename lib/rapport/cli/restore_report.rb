module Rapport
  class CLI
    # What a restore brought back that acts on its own: the events feed's new
    # epoch, and the API tokens and inbound webhooks that work again.
    module RestoreReport
      module_function

      def print(result, cli)
        if result.events_epoch
          cli.out.puts "New event ids start after #{result.event_ids_after}, past every id this data folder had used; " \
            "the events feed has a new epoch (#{result.events_epoch}), so API clients that poll it start over."
        end
        tokens = ApiToken.active.includes(:user).ordered.to_a
        hooks = InboundWebhook.active.order(:id).to_a
        return if tokens.empty? && hooks.empty?

        cli.out.puts "Active again in the restored data:"
        tokens.each { |t| cli.out.puts "  API token ##{t.id} #{t.prefix}... \"#{t.name}\" for #{t.user.email_address}" }
        hooks.each { |h| cli.out.puts "  Inbound webhook ##{h.id} \"#{h.name}\"" }
        cli.out.puts "Revoke a token with bin/rapport token revoke <id> or under /settings/api; " \
          "turn an inbound webhook off under /inbound_webhooks."
      rescue ActiveRecord::ActiveRecordError => e
        cli.err.puts "rapport: could not list the restored API tokens and inbound webhooks (#{e.message})"
      end
    end
  end
end
