module Rapport
  module Webhooks
    # Processes a generic JSON or form-encoded lead payload for an InboundWebhook:
    # upserts an optional company, upserts the contact, optionally creates a deal
    # and logs an activity note.
    class InboundProcessor
      Result = Data.define(:action, :contact_id, :company_id, :deal_id, :activity_id)

      def initialize(inbound_webhook, payload)
        @hook = inbound_webhook
        @payload = normalize_payload(payload)
      end

      def call
        actor = @hook.resolved_owner
        raise Rapport::Records::ValidationError.new("No active user available to own inbound leads") unless actor

        agent_name = "Inbound: #{@hook.name}"
        company_id = upsert_company(actor: actor, agent_name: agent_name)
        contact_result = upsert_contact(company_id: company_id, actor: actor, agent_name: agent_name)
        contact_id = contact_result[:record][:id]
        deal_id = create_deal_if_configured(contact_id: contact_id, company_id: company_id, actor: actor, agent_name: agent_name)
        activity_id = log_activity_if_configured(contact_id: contact_id, deal_id: deal_id, actor: actor, agent_name: agent_name)

        @hook.record_receipt!

        Result.new(
          action: contact_result[:action],
          contact_id: contact_id,
          company_id: company_id,
          deal_id: deal_id,
          activity_id: activity_id
        )
      end

      private
        def normalize_payload(raw)
          return {} unless raw.is_a?(Hash)

          raw.deep_stringify_keys
        end

        def contact_source
          @payload["contact"].is_a?(Hash) ? @payload["contact"] : @payload
        end

        def upsert_company(actor:, agent_name:)
          company_hash = if @payload["company"].is_a?(Hash)
            @payload["company"]
          else
            name = @payload["company"].is_a?(String) ? @payload["company"] : @payload["company_name"]
            website = @payload["company_website"]
            return nil if name.to_s.strip.empty?

            { "name" => name, "website" => website }.compact
          end

          return nil if company_hash["name"].to_s.strip.empty?

          attrs = company_hash.slice("name", "website", "phone", "address", "notes", "external_id", "custom", "tags")
          result = Rapport::Records.upsert("company", attrs, actor: actor, agent_name: agent_name)
          result[:record][:id]
        end

        def upsert_contact(company_id:, actor:, agent_name:)
          src = contact_source
          first_name = src["first_name"].to_s.strip
          last_name = src["last_name"].to_s.strip

          if first_name.empty? && src["name"].to_s.strip != ""
            parts = src["name"].to_s.strip.split(/\s+/, 2)
            first_name = parts[0].to_s
            last_name = parts[1].to_s if last_name.empty? && parts[1]
          end

          email = src["email"].to_s.strip.presence
          if first_name.empty? && email
            first_name = email.split("@", 2).first.to_s.tr("._+-", " ").strip
          end

          raise Rapport::Records::ValidationError.new("Lead payload must include first_name, name, or email") if first_name.empty?

          attrs = {
            "first_name" => first_name,
            "last_name" => last_name.presence,
            "email" => email,
            "phone" => src["phone"].to_s.strip.presence,
            "title" => src["title"].to_s.strip.presence,
            "notes" => src["notes"].to_s.strip.presence,
            "external_id" => src["external_id"].to_s.strip.presence,
            "company_id" => company_id
          }.compact

          attrs["custom"] = src["custom"] if src["custom"].is_a?(Hash) && src["custom"].any?

          tags = merged_tags(src["tags"] || @payload["tags"])
          attrs["tags"] = tags if tags.any?

          Rapport::Records.upsert("contact", attrs, actor: actor, agent_name: agent_name)
        end

        def create_deal_if_configured(contact_id:, company_id:, actor:, agent_name:)
          deal_hash = @payload["deal"].is_a?(Hash) ? @payload["deal"] : {}
          wants_deal = @hook.create_deal? || deal_hash.any? || @payload["deal_name"].to_s.strip != ""
          return nil unless wants_deal

          pipeline = @hook.resolved_pipeline
          stage = @hook.resolved_stage(pipeline)
          return nil unless pipeline && stage

          deal_name = deal_hash["name"].presence || @payload["deal_name"].presence || default_deal_name
          attrs = {
            "name" => deal_name,
            "contact_id" => contact_id,
            "company_id" => company_id,
            "owner_id" => actor.id,
            "pipeline_id" => pipeline.id,
            "stage_id" => stage.id,
            "value" => deal_hash["value"] || @payload["deal_value"] || 0,
            "expected_close_on" => deal_hash["expected_close_on"].presence || @payload["expected_close_on"].presence,
            "external_id" => deal_hash["external_id"].presence
          }.compact

          attrs["custom"] = deal_hash["custom"] if deal_hash["custom"].is_a?(Hash) && deal_hash["custom"].any?
          tags = merged_tags(deal_hash["tags"])
          attrs["tags"] = tags if tags.any?

          created = Rapport::Records.create("deal", attrs, actor: actor, agent_name: agent_name)
          created[:id]
        end

        def log_activity_if_configured(contact_id:, deal_id:, actor:, agent_name:)
          return nil unless @hook.create_activity?

          body = [
            @payload["message"].to_s.strip.presence,
            @payload["note"].to_s.strip.presence,
            @payload["comments"].to_s.strip.presence,
            @payload["body"].to_s.strip.presence
          ].compact.first

          if body.nil? && @payload["source"].to_s.strip != ""
            body = "Inbound lead from #{@payload['source'].to_s.strip}"
          end
          return nil if body.blank?

          subject_type = deal_id ? "Deal" : "Contact"
          subject_id = deal_id || contact_id

          activity = Rapport::Records.log_activity(
            subject_type: subject_type,
            subject_id: subject_id,
            kind: "note",
            body: body,
            actor: actor,
            agent_name: agent_name
          )
          activity[:id]
        end

        def default_deal_name
          src = contact_source
          who = src["name"].presence || [ src["first_name"], src["last_name"] ].compact_blank.join(" ").presence || src["email"].presence || "Inbound lead"
          "#{who} — #{@hook.name}"
        end

        def merged_tags(raw_tags)
          payload_tags = case raw_tags
          when String then raw_tags.split(",")
          when Array then raw_tags
          else []
          end
          (@hook.default_tags + payload_tags).map { |t| t.to_s.strip.downcase }.reject(&:empty?).uniq
        end
    end
  end
end
