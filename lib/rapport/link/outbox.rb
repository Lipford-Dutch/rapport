require "json"

module Rapport
  module Link
    # Events Rapport sends its peers (SPEC §8.1, §11.4): deal.won, deal.lost,
    # deal.reopened and deal.stage_changed for deals linked to a peer's record,
    # and link.created / link.deleted when a member links or unlinks one here.
    # Each is written to the connection's outbox, from which it is pushed (when
    # the peer takes pushes) and served on the pull feed.
    module Outbox
      DEAL_EVENTS = %w[deal.won deal.lost deal.reopened deal.stage_changed].freeze

      module_function

      # Called for every DomainEvent; only accepted linked deals produce Link events.
      def record_domain_event(domain_event)
        return unless DEAL_EVENTS.include?(domain_event.event_type) && domain_event.subject_type == "Deal"
        return unless LinkedRecord.accepted.exists?(subject_type: "Deal", subject_id: domain_event.subject_id)

        deal = Deal.readonly.find_by(id: domain_event.subject_id)
        return unless deal

        # The committed row can be several writes ahead of this event.
        # Use the snapshot for the fields that the Link serializers read.
        deal.assign_attributes(domain_event.payload.slice("name", "stage_id", "company_id", "value", "closed_at"))

        LinkedRecord.for_subject(deal).accepted.group_by(&:link_connection).each do |connection, links|
          next unless writes_for?(connection)

          targets = links.select { |link| %w[project card].include?(link.remote_type) || !connection.cairn? }
          next if targets.empty?

          envelope = envelope(
            connection,
            type: domain_event.event_type,
            subject: deal_ref(connection, deal),
            links: targets.first(50).map(&:remote_ref),
            data: deal_data(connection, deal, domain_event),
            actor: actor(domain_event.actor, domain_event.agent_name),
            occurred_at: domain_event.occurred_at
          )
          write(connection, envelope, subject: deal)
        end
      rescue StandardError => e
        # A Link event must never stop the CRM change that caused it.
        Rails.logger.error("[link] outbox skipped #{domain_event.event_type}: #{e.class}: #{e.message}")
        nil
      end

      # link.created / link.deleted for a link a member made or removed here.
      def record_link_change(linked_record, type, by: Current.user)
        connection = linked_record.link_connection
        return unless writes_for?(connection)

        envelope = envelope(
          connection,
          type: type,
          subject: linked_record.local_ref,
          links: [ linked_record.remote_ref ],
          data: {},
          actor: actor(by, Current.agent_name),
          occurred_at: Time.current
        )
        write(connection, envelope, subject: linked_record.subject)
      end

      def writes_for?(connection)
        !connection.revoked? && (connection.pushes? || connection.granted_to_peer?("events:read"))
      end

      def envelope(connection, type:, subject:, links:, data:, actor:, occurred_at:, cause: nil)
        {
          protocol: PROTOCOL,
          id: Tokens.event_id,
          type: type,
          occurred_at: occurred_at.utc.iso8601,
          source: { app: APP, instance_id: LinkIdentity.instance_id },
          subject: subject,
          actor: actor,
          links: links,
          cause: cause,
          data: data
        }
      end

      def write(connection, envelope, subject: nil)
        document = JSON.parse(JSON.generate(envelope))
        schema = connection.cairn? ? "rapport-cairn-events" : "event-envelope"
        problems = Contract.errors(schema, document)
        if problems.any?
          Rails.logger.error("[link] not sending #{envelope[:type]} to #{connection.public_id}: #{problems.join('; ')}")
          return nil
        end

        event = connection.outbox_events.create!(
          event_id: envelope[:id], event_type: envelope[:type],
          subject_type: subject&.class&.name, subject_id: subject&.id,
          body: JSON.generate(envelope), occurred_at: Time.iso8601(envelope[:occurred_at]),
          delivery_state: connection.pushes? ? "pending" : "pull_only"
        )
        LinkDeliveryJob.perform_later(connection.id) if connection.active? && connection.pushes?
        event
      end

      def deal_ref(connection, deal)
        {
          app: APP, instance_id: LinkIdentity.instance_id, type: "deal", id: deal.id.to_s,
          url: "#{connection.local_origin}/deals/#{deal.id}", title: Previews.text(deal.name, 200)
        }
      end

      def deal_data(connection, deal, domain_event)
        deal_part = {
          id: deal.id.to_s, title: Previews.text(deal.name, 200),
          url: "#{connection.local_origin}/deals/#{deal.id}", stage: Previews.text(deal.stage&.name, 200)
        }
        company = deal.company && {
          id: deal.company.id.to_s, name: Previews.text(deal.company.name, 200),
          url: "#{connection.local_origin}/companies/#{deal.company.id}"
        }

        case domain_event.event_type
        when "deal.won"
          data = { deal: deal_part, company: company, won_at: (deal.closed_at || domain_event.occurred_at).utc.iso8601 }
          if connection.share_deal_value? && deal.value
            data[:value] = { amount: format("%.2f", deal.value), currency: Rapport::Money.code }
          end
          data
        when "deal.stage_changed"
          payload = domain_event.payload || {}
          from = Stage.find_by(id: payload["from_stage_id"])&.name
          to = Stage.find_by(id: payload["to_stage_id"])&.name || deal.stage&.name
          { deal: deal_part, from_stage: Previews.text(from.presence || "Unknown", 200), to_stage: Previews.text(to, 200) }
        else
          { deal: deal_part, company: company }
        end
      end

      # A display name only, never an email (SPEC §8.1).
      def actor(user, agent_name)
        name = agent_name.presence || user&.name
        name = name.to_s.gsub(/[[:cntrl:]@]/, " ").squish.truncate(100)
        return nil if name.blank?

        { kind: agent_name.present? ? "agent" : "person", name: name }
      end
    end
  end
end
