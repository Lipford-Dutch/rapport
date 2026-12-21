require "json"

module Rapport
  module Link
    # Events a peer sends Rapport (SPEC §8.2, §8.3, §11.4, §11.5). A push is
    # checked in the spec's order (token, timestamp window, signature over the
    # raw body, schema, id = webhook-id), recorded once by id and processed
    # after the reply. Accepted Cairn events become one system timeline entry
    # per linked deal or company, written by "Cairn".
    module Inbound
      NOTE_TYPES = %w[project.created todo_list.completed hill_chart.milestone project.archived project.restored].freeze

      module_function

      # Returns :accepted or :duplicate; raises Link::Error.
      def receive_push(connection, raw_body:, headers:, now: Time.now.to_i)
        secret = connection.inbound_signing_secret
        raise Error.new("unauthorized", "This connection has no signing secret; pair again.") unless secret

        problem = Signature.verify(secret: secret, id: headers["webhook-id"], timestamp: headers["webhook-timestamp"],
          signature: headers["webhook-signature"], body: raw_body, now: now)
        if problem == "timestamp_out_of_window"
          raise Error.new(problem, "webhook-timestamp must be Unix seconds within 300 seconds of now.")
        elsif problem
          raise Error.new(problem, "No v1 signature in webhook-signature matches the body.")
        end

        document = parse(raw_body)
        check!(connection, document)
        if document["id"] != headers["webhook-id"]
          raise Error.new("invalid_request", "The event id must equal the webhook-id header.")
        end
        record(connection, document, raw_body, via: "push")
      end

      def parse(raw_body)
        document = JSON.parse(raw_body)
        raise Error.new("invalid_request", "The body must be a JSON object.") unless document.is_a?(Hash)

        document
      rescue JSON::ParserError
        raise Error.new("invalid_request", "The body is not valid JSON.")
      end

      # Envelope, then profile, then that it comes from the paired install.
      def check!(connection, document)
        if document.key?("protocol") && document["protocol"] != PROTOCOL
          raise Error.new("protocol_unsupported", "This install speaks link/v1 only.")
        end
        if Contract.errors("event-envelope", document).any?
          raise Error.new("invalid_request", "The event does not match the link/v1 event envelope.")
        end
        if connection.cairn? && Contract.errors("rapport-cairn-events", document).any?
          raise Error.new("invalid_request", "The event does not match the rapport-cairn profile.")
        end
        source = document["source"]
        unless source["app"] == connection.peer_app && source["instance_id"] == connection.peer_instance_id
          raise Error.new("invalid_request", "The event's source is not the install this connection paired with.")
        end
      end

      # Records the event once by id; a copy seen before is acknowledged and
      # ignored. Processing happens in LinkEventJob, after the reply.
      def record(connection, document, raw_body, via:)
        return :duplicate if connection.received_events.exists?(event_id: document["id"])

        received = connection.received_events.create!(
          event_id: document["id"], event_type: document["type"], received_via: via, body: raw_body
        )
        LinkEventJob.perform_later(received.id)
        :accepted
      rescue ActiveRecord::RecordNotUnique
        :duplicate
      end

      # ------------------------------------------------------- processing

      def process(received)
        return received.outcome if received.processed_at

        connection = received.link_connection
        document = received.document
        outcome =
          if connection.revoked?
            "ignored_revoked"
          elsif document["cause"].present? && LinkOutboxEvent.exists?(event_id: document["cause"])
            "ignored_loop" # SPEC §8.1: never act on an echo of our own event.
          elsif !connection.cairn?
            "ignored_profile"
          else
            apply(connection, document)
          end
        received.update!(processed_at: Time.current, outcome: outcome)
        outcome
      end

      def apply(connection, document)
        targets = targets(connection, document)
        return "no_local_record" if targets.empty?

        case document["type"]
        when "link.created"
          statuses = targets.filter_map { |record| link!(connection, record, document["subject"])&.status }
          if statuses.include?("accepted")
            "linked"
          elsif statuses.include?("pending")
            "pending_approval"
          else
            "no_local_record"
          end
        when "link.deleted"
          subject = document["subject"]
          targets.each do |record|
            LinkedRecord.where(link_connection: connection, subject: record,
              remote_type: subject["type"], remote_id: subject["id"]).destroy_all
          end
          "unlinked"
        when *NOTE_TYPES
          if document["type"] == "project.created"
            targets.each { |record| link!(connection, record, document["subject"]) }
          end
          linked = targets.select { |record| LinkedRecord.accepted.exists?(link_connection: connection, subject: record) }
          expire_previews(connection, document)
          written = linked.count { |record| note!(connection, record, document) }
          written.positive? ? "noted" : "nothing_linked"
        else
          "ignored_type"
        end
      end

      # The event's links: Rapport deals and companies, on this install's
      # origin for this connection, that exist.
      def targets(connection, document)
        Array(document["links"]).filter_map do |ref|
          next unless ref["app"] == APP && %w[deal company].include?(ref["type"])
          next unless Origin.same?(ref["url"], connection.local_origin)

          path = ref["type"] == "deal" ? "/deals/#{ref['id']}" : "/companies/#{ref['id']}"
          next unless ref["url"] == "#{connection.local_origin}#{path}"

          (ref["type"] == "deal" ? Deal : Company).find_by(id: ref["id"].to_i) if ref["id"].match?(/\A[1-9][0-9]{0,17}\z/)
        end.uniq
      end

      # A link initiated by the peer is accepted automatically only when this
      # install already has an accepted link on that record for this connection;
      # otherwise it waits for a member's approval before previews or events open.
      def link!(connection, record, remote)
        return nil unless connection.peer_url?(remote["url"])

        existing = LinkedRecord.find_by(link_connection: connection, subject: record,
          remote_type: remote["type"], remote_id: remote["id"])
        return existing if existing

        status = LinkedRecord.accepted.exists?(link_connection: connection, subject: record) ? "accepted" : "pending"
        LinkedRecord.create!(
          link_connection: connection, subject: record,
          remote_type: remote["type"], remote_id: remote["id"],
          remote_app: connection.peer_app, remote_url: remote["url"],
          remote_title: remote["title"], created_from: "peer", status: status
        )
      rescue ActiveRecord::RecordNotUnique
        LinkedRecord.find_by(link_connection: connection, subject: record,
          remote_type: remote["type"], remote_id: remote["id"])
      end

      # A changed remote record is fetched again on the next look.
      def expire_previews(connection, document)
        project_id = document.dig("data", "project", "id") || (document.dig("subject", "type") == "project" && document.dig("subject", "id"))
        return unless project_id

        connection.linked_records.where(remote_type: "project", remote_id: project_id.to_s)
          .update_all(preview_fetched_at: nil, preview_attempted_at: nil)
      end

      # One system entry per (event id, record); never resets last activity.
      def note!(connection, record, document)
        Activity.create!(
          subject: record, kind: "note", system_entry: true, agent_name: connection.peer_name,
          body: body_for(document), link_url: url_for(connection, document), link_event_id: document["id"],
          occurred_at: Time.iso8601(document["occurred_at"])
        )
        true
      rescue ActiveRecord::RecordNotUnique
        false
      end

      # The peer record's address, only when it is on the peer's origin.
      def url_for(connection, document)
        url = document.dig("subject", "url")
        connection.peer_url?(url) ? url : nil
      end

      # SPEC §11.5 wording.
      def body_for(document)
        data = document["data"] || {}
        project = data.dig("project", "name").to_s
        case document["type"]
        when "project.created"
          template = data.dig("template", "name")
          "Cairn: Project '#{project}' started#{template.present? ? " from template '#{template}'" : ''}"
        when "todo_list.completed"
          "Cairn: To-do list '#{data.dig('todo_list', 'name')}' completed (#{data.dig('progress', 'done')} of #{data.dig('progress', 'total')} done)"
        when "hill_chart.milestone"
          data["milestone"] == "done" ? "Cairn: #{project} is done (hill chart reached 100)" : "Cairn: #{project} is over the hill"
        when "project.archived" then "Cairn: Project '#{project}' archived"
        when "project.restored" then "Cairn: Project '#{project}' restored"
        end
      end
    end
  end
end
