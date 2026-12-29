module Rapport
  module Webhooks
    # Processes a generic JSON or form-encoded lead payload for an InboundWebhook:
    # finds or creates an optional company and the contact, optionally creates a
    # deal (with automatic deals on, only when the contact has no open deal this
    # webhook opened) and logs the message. The payload is untrusted: a match is by email
    # (contact) and website host or name (company) only, never by external_id,
    # and the webhook's on_existing_contact setting decides what a match may
    # change (see LeadMerge). Anything not saved is kept on the timeline.
    class InboundProcessor
      Result = Data.define(:action, :contact_id, :company_id, :deal_id, :activity_id)

      def initialize(inbound_webhook, payload)
        @hook = inbound_webhook
        @payload = raw_hash(payload)
        @differences = []
      end

      def call
        actor = @hook.resolved_owner
        raise Rapport::Records::ValidationError.new("No active user available to own inbound leads") unless actor

        @actor = actor
        @agent_name = "Inbound: #{@hook.name}"
        # SQLite starts a write transaction before the first lookup, so a
        # concurrent delivery sees the company and contact the first one added.
        company_id, action, contact_id = ApplicationRecord.transaction do
          matched_company_id = find_or_create_company
          [ matched_company_id, *find_or_create_contact(matched_company_id) ]
        end
        deal_id = create_deal_if_configured(contact_id: contact_id, company_id: company_id)
        activity_id = log_entry(action: action, contact_id: contact_id, deal_id: deal_id)

        @hook.record_receipt!
        Result.new(action: action, contact_id: contact_id, company_id: company_id, deal_id: deal_id, activity_id: activity_id)
      end

      private
        def raw_hash(raw)
          raw.is_a?(Hash) ? raw.deep_stringify_keys : {}
        end

        def contact_source
          @payload["contact"].is_a?(Hash) ? @payload["contact"] : @payload
        end

        def find_or_create_company
          attrs = LeadPayload.company_attrs(@payload)
          return nil unless attrs

          existing = Rapport::Records.find_upsert_by_field("company", attrs, "website") if attrs["website"].present?
          existing ||= Rapport::Records.find_upsert_by_field("company", attrs, "name")
          return Rapport::Records.create("company", with_owner(attrs), actor: @actor, agent_name: @agent_name)[:id] unless existing

          merge_into(existing, attrs, prefix: "Company #{existing.name}: ")
          existing.id
        end

        def find_or_create_contact(company_id)
          attrs, derived_name = LeadPayload.contact_attrs(contact_source, company_id: company_id)
          attrs["tags"] = merged_tags(contact_source["tags"] || @payload["tags"])
          attrs.delete("tags") if attrs["tags"].empty?

          existing = Rapport::Records.find_upsert_by_field("contact", attrs, "email") if attrs["email"]
          return [ "created", Rapport::Records.create("contact", with_owner(attrs), actor: @actor, agent_name: @agent_name)[:id] ] unless existing

          attrs.delete("first_name") if derived_name
          [ merge_into(existing, attrs) ? "updated" : "unchanged", existing.id ]
        end

        # Applies what the setting allows; returns whether the record changed.
        def merge_into(record, attrs, prefix: "")
          merge = LeadMerge.new(record, attrs, policy: @hook.on_existing_contact)
          note_differences(merge, prefix: prefix)
          @matched = true if record.is_a?(Contact)
          changes = merge.changes
          changes = with_owner(changes) if record.owner_id.nil? && @hook.on_existing_contact != "never"
          return false if changes.empty?

          kind = record.is_a?(Contact) ? "contact" : "company"
          Rapport::Records.update(kind, record.id, changes, actor: @actor, agent_name: @agent_name)
          true
        end

        def note_differences(merge, prefix:)
          @differences.concat(merge.differences.map { |d| d.with(label: "#{prefix}#{d.label}") })
        end

        # The webhook's default owner on a contact or company: set on one the
        # lead creates, and on a matched one only when it has no owner.
        def with_owner(attrs)
          owner = @hook.lead_owner
          owner ? attrs.merge("owner_id" => owner.id) : attrs
        end

        def create_deal_if_configured(contact_id:, company_id:)
          deal_hash = @payload["deal"].is_a?(Hash) ? @payload["deal"] : {}
          wants_deal = @hook.create_deal? || deal_hash.any? || @payload["deal_name"].to_s.strip != ""
          return nil unless wants_deal

          # One transaction, which SQLite runs one at a time, so that two copies
          # of a lead arriving together do not both find no open deal.
          Deal.transaction do
            open_deal = @hook.deals.active.open.where(contact_id: contact_id).order(:id).last if @hook.create_deal?
            if open_deal
              keep_deal_values(open_deal, deal_hash)
              open_deal.id
            else
              create_deal(deal_hash, contact_id: contact_id, company_id: company_id)
            end
          end
        end

        # What a repeat lead said about its deal stays off the open one and is
        # reported for the timeline.
        def keep_deal_values(deal, deal_hash)
          attrs = LeadPayload.deal_attrs(@payload, deal_hash, default_name: nil)
          attrs.delete("value") if deal_hash["value"].nil? && @payload["deal_value"].nil?
          attrs["tags"] = clean_tags(deal_hash["tags"])
          note_differences(LeadMerge.new(deal, attrs, policy: "never"), prefix: "Deal #{deal.name}: ")
        end

        def create_deal(deal_hash, contact_id:, company_id:)
          pipeline = @hook.resolved_pipeline
          stage = @hook.resolved_stage(pipeline)
          return nil unless pipeline && stage

          attrs = LeadPayload.deal_attrs(@payload, deal_hash, default_name: default_deal_name).merge(
            "contact_id" => contact_id, "company_id" => company_id, "owner_id" => @actor.id,
            "pipeline_id" => pipeline.id, "stage_id" => stage.id
          ).compact
          tags = merged_tags(deal_hash["tags"])
          attrs["tags"] = tags if tags.any?

          deal_id = Rapport::Records.create("deal", attrs, actor: @actor, agent_name: @agent_name)[:id]
          Deal.where(id: deal_id).update_all(inbound_webhook_id: @hook.id)
          deal_id
        end

        # A new lead's message goes on its deal or contact when the webhook logs
        # messages. A lead that matched a record, or carried values that were not
        # saved, always gets one entry on the contact so nothing sent is lost.
        def log_entry(action:, contact_id:, deal_id:)
          message = LeadPayload.message(@payload)
          if @matched || @differences.any?
            body = LeadPayload.entry_body(message, @differences)
            subject_type, subject_id = "Contact", contact_id
          else
            return nil unless @hook.create_activity?

            body = message
            subject_type, subject_id = deal_id ? [ "Deal", deal_id ] : [ "Contact", contact_id ]
          end
          return nil if body.blank?

          Rapport::Records.log_activity(
            subject_type: subject_type, subject_id: subject_id, kind: "note",
            body: body.truncate(ApplicationRecord::LONG_TEXT_MAX), actor: @actor, agent_name: @agent_name
          )[:id]
        end

        def default_deal_name
          src = contact_source
          who = src["name"].presence || [ src["first_name"], src["last_name"] ].compact_blank.join(" ").presence || src["email"].presence || "Inbound lead"
          "#{who} — #{@hook.name}"
        end

        def merged_tags(raw_tags)
          (@hook.default_tags + clean_tags(raw_tags)).uniq
        end

        def clean_tags(raw_tags)
          list = case raw_tags
          when String then raw_tags.split(",")
          when Array then raw_tags
          else []
          end
          list.map { |t| t.to_s.strip.downcase }.reject(&:empty?).uniq
        end
    end
  end
end
