# What an inbound lead may change on a contact or company it matches, and
# whether old-style signatures (no timestamp) are still accepted. Webhooks that
# exist now keep the old signatures; new ones default to the strict form.
class AddLeadSettingsToInboundWebhooks < ActiveRecord::Migration[8.1]
  def change
    add_column :inbound_webhooks, :on_existing_contact, :string, default: "blanks", null: false
    add_column :inbound_webhooks, :accept_legacy_signatures, :boolean, default: false, null: false

    reversible do |dir|
      dir.up { execute "UPDATE inbound_webhooks SET accept_legacy_signatures = 1" }
    end
  end
end
