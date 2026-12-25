# Which inbound webhook opened a deal, so that a repeat lead does not open a
# second one. Deals made any other way, and those already there, have none.
class AddInboundWebhookToDeals < ActiveRecord::Migration[8.1]
  def change
    add_reference :deals, :inbound_webhook, foreign_key: { on_delete: :nullify }
  end
end
