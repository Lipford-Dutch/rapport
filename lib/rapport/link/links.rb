module Rapport
  module Link
    # What a member does with links from a deal or company page: link a
    # record in a connected app by its address, unlink it, or (rapport-cairn
    # profile, SPEC §11.2) start a Cairn project from a won deal.
    module Links
      class Failed < StandardError; end

      PROJECT_TYPES = %w[project card].freeze

      module_function

      # Links subject to the record at url on connection's peer. The peer's
      # preview of the URL confirms the record and gives its type and id.
      def attach!(subject:, connection:, url:, by: Current.user)
        url = url.to_s.strip
        raise Failed, "Paste the address of a #{connection.peer_name} record." if url.empty?
        unless connection.peer_url?(url)
          raise Failed, "That address is not on #{connection.peer_origin}, the #{connection.peer_name} this install is connected to."
        end
        unless connection.active? && connection.granted_by_peer?("previews:read")
          raise Failed, "#{connection.peer_name} is #{connection.status}; resume the connection first."
        end

        response = connection.call_peer(:post, "/previews", body: { protocol: PROTOCOL, refs: [ { url: url } ] }, timeout: PREVIEW_TIMEOUT)
        document = response.json
        unless response.status == 200 && document.is_a?(Hash) && Contract.valid?("previews-response", document)
          raise Failed, "#{connection.peer_name} could not be asked about that address right now (#{response.error_code || "HTTP #{response.status}"})."
        end
        preview = document.dig("previews", 0, "preview")
        raise Failed, "#{connection.peer_name} has no record at that address that it shares with this install." unless preview
        if connection.cairn? && !PROJECT_TYPES.include?(preview["type"])
          raise Failed, "Link a Cairn project or card."
        end
        raise Failed, "That record's address is not on #{connection.peer_origin}." unless connection.peer_url?(preview["url"])

        link = LinkedRecord.find_or_initialize_by(link_connection: connection, subject: subject,
          remote_type: preview["type"], remote_id: preview["id"])
        created = link.new_record?
        link.assign_attributes(remote_app: connection.peer_app, remote_url: preview["url"],
          status: "accepted", created_by: link.created_by || by)
        link.save!
        link.store_preview!(preview, cache_seconds: document["cache_seconds"].to_i)
        Outbox.record_link_change(link, "link.created", by: by) if created
        link
      rescue Client::Failure => e
        raise Failed, e.message
      end

      def approve!(link, by: Current.user)
        link.approve!(by: by)
        link
      end

      def detach!(link, by: Current.user)
        link.destroy!
        Outbox.record_link_change(link, "link.deleted", by: by)
        link
      end

      # One idempotency key per win: a double-click sends the same key, while
      # reopening and winning the deal again gets a fresh key.
      def cairn_project_idempotency_key(deal)
        won_at = deal.closed_at
        won_at ? "rapport:deal:#{deal.id}:won:#{won_at.utc.strftime('%Y%m%dT%H%M%S%6NZ')}" : "rapport:deal:#{deal.id}:won"
      end

      # Start a Cairn project from a won deal (SPEC §11.2): only from this
      # click, with an Idempotency-Key scoped to this win, a closed body (no
      # description, notes, value or contact data). Returns [link, skipped].
      def start_cairn_project!(deal:, connection:, name:, template_id:, member_emails:, by: Current.user)
        raise Failed, "Only a won deal can start a project." unless deal.won?
        raise Failed, "This connection cannot start projects." unless connection.can_start_cairn_projects?

        body = {
          protocol: PROTOCOL,
          name: Previews.text(name.presence || deal.name, 200),
          template_id: template_id.to_s.strip.presence,
          member_emails: Array(member_emails).map { |e| e.to_s.strip.downcase }.reject(&:empty?).uniq.first(50),
          external_ref: {
            app: APP, type: "deal", id: deal.id.to_s,
            url: "#{connection.local_origin}/deals/#{deal.id}", title: Previews.text(deal.name, 200)
          },
          trigger: "user_action"
        }
        if Contract.errors("rapport-cairn-project-create-request", JSON.parse(JSON.generate(body))).any?
          raise Failed, "Check the project name, template id and members: one of them is not accepted by Cairn."
        end

        response = connection.call_peer(:post, "/projects", base_path: "/api", body: body,
          headers: { "Idempotency-Key" => cairn_project_idempotency_key(deal) })
        document = response.json
        unless [ 200, 201 ].include?(response.status)
          message = case response.error_code
          when "idempotency_conflict" then "A project for this deal is already being started, or was started with other details."
          when "scope_missing", "forbidden" then "Cairn did not allow this install to start that project."
          else "Cairn did not start the project (#{response.error_code || "HTTP #{response.status}"})."
          end
          raise Failed, message
        end
        unless document.is_a?(Hash) && Contract.valid?("rapport-cairn-project-create-response", document)
          raise Failed, "Cairn answered, but not with a link/v1 project reply."
        end
        project = document["project"]
        unless connection.peer_url?(project["url"]) && document.dig("external_ref", "id") == deal.id.to_s
          raise Failed, "Cairn's reply named another record; nothing was linked."
        end

        link = LinkedRecord.find_or_create_by!(link_connection: connection, subject: deal,
          remote_type: "project", remote_id: project["id"]) do |record|
          record.remote_app = connection.peer_app
          record.remote_url = project["url"]
          record.remote_title = project["title"]
          record.created_by = by
          record.created_from = "local"
        end
        [ link, Array(document["skipped_member_emails"]) ]
      rescue Client::Failure => e
        raise Failed, e.message
      end
    end
  end
end
