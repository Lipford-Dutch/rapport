module Rapport
  module Link
    # Pairing (SPEC §5): the issuer mints a one-use code; the initiator pastes
    # the issuer's origin and code, sends its own inbound credentials, and
    # stores the issuer's. Both sides are then active.
    module Pairing
      # A pairing the owner started here that did not complete; the message
      # says why in a sentence.
      class Failed < StandardError; end

      module_function

      # The origin this install tells a peer, from RAPPORT_URL or else the
      # address the owner is using.
      def local_origin(request_base_url = nil)
        raw = Rails.configuration.x.rapport_url.presence || request_base_url
        Origin.normalize!(raw)
      rescue Origin::Invalid
        raise Failed, "This install's address (#{raw.presence || 'unknown'}) is not an https:// origin. " \
          "Set RAPPORT_URL to the address people use to open rapport, such as https://crm.example.com."
      end

      # ------------------------------------------------------------ issuer

      # POST /api/link/v1/pair. Returns the 201 document; raises Link::Error.
      def accept!(document)
        unless document.is_a?(Hash)
          raise Error.new("invalid_request", "The body must be a JSON object.")
        end
        if document.key?("protocol") && document["protocol"] != PROTOCOL
          raise Error.new("protocol_unsupported", "This install speaks link/v1 only.")
        end
        if Contract.errors("pair-request", document).any?
          raise Error.new("invalid_request", "The pairing request does not match the link/v1 pair-request schema.")
        end

        code = LinkPairingCode.find_presented(document["code"])
        raise Error.new("pairing_code_invalid", "That pairing code is not valid. Ask the other app's owner for a new one.") unless code

        peer = document["peer"]
        if peer["instance_id"] == LinkIdentity.instance_id
          raise Error.new("invalid_request", "An install cannot pair with itself.")
        end
        if LinkConnection.not_revoked.exists?(peer_instance_id: peer["instance_id"])
          raise Error.new("invalid_request", "This install is already connected to that app. Disconnect it first.")
        end
        if (peer["server_origin"].present? || Origin.development?(peer["origin"])) && !code.allow_private
          raise Error.new("address_not_allowed", "This pairing code does not allow private or development addresses.")
        end

        inbound_token = Tokens.token
        inbound_secret = Tokens.signing_secret
        connection = nil
        LinkConnection.transaction do
          unless code.consume!
            raise Error.new("pairing_code_invalid", "That pairing code is not valid. Ask the other app's owner for a new one.")
          end

          connection = LinkConnection.create!(
            public_id: Tokens.connection_id, role: "issuer",
            peer_app: peer["app"], peer_version: peer["version"], peer_instance_id: peer["instance_id"],
            peer_origin: peer["origin"], peer_server_origin: peer["server_origin"], peer_receives_push: peer["receives_push"],
            local_origin: code.local_origin, local_server_origin: code.local_server_origin, local_receives_push: code.receives_push,
            status: "active", inbound_token: inbound_token, inbound_signing_secret: inbound_secret,
            outbound_token: document.dig("credentials", "token"),
            outbound_signing_secret: document.dig("credentials", "signing_secret"),
            scopes_granted_to_peer: Array(code.scopes), scopes_granted_by_peer: Link.scope_list(document["scopes"]),
            allow_private: code.allow_private, created_by: code.created_by
          )
          code.update_columns(link_connection_id: connection.id)
        end

        {
          protocol: PROTOCOL,
          connection_id: connection.public_id,
          peer: local_identity(connection.local_origin, connection.local_server_origin, connection.local_receives_push),
          credentials: { token: inbound_token, signing_secret: inbound_secret },
          scopes: Array(connection.scopes_granted_to_peer),
          created_at: connection.created_at.utc.iso8601
        }
      end

      # --------------------------------------------------------- initiator

      # The owner pasted another app's origin and code. Returns the new
      # connection; raises Failed with a sentence for the owner.
      def initiate!(origin:, code:, scopes:, allow_private:, receives_push:, local_origin:, local_server_origin: nil, by: nil)
        origin = Origin.normalize!(origin)
        if Origin.development?(origin) && !allow_private
          raise Failed, "#{origin} is a development address. Tick \"Allow private addresses\" to pair with it."
        end
        code = code.to_s.strip
        raise Failed, "A pairing code starts with ldpair_. Copy it again from the other app." unless code.match?(/\Aldpair_[1-9A-HJ-NP-Za-km-z]{16,32}\z/)
        local_server_origin = Origin.normalize!(local_server_origin, server: true) if local_server_origin.present?

        discovery = fetch_discovery(origin, allow_private)
        if discovery["instance_id"] == LinkIdentity.instance_id
          raise Failed, "That address is this install. Pair with another app."
        end
        if discovery["instance_id"] && LinkConnection.not_revoked.exists?(peer_instance_id: discovery["instance_id"])
          raise Failed, "This install is already connected to that app. Disconnect it first."
        end

        inbound_token = Tokens.token
        inbound_secret = Tokens.signing_secret
        granted = Link.scope_list(scopes) & OFFERED_SCOPES
        request = {
          protocol: PROTOCOL,
          code: code,
          peer: local_identity(local_origin, local_server_origin, receives_push),
          credentials: { token: inbound_token, signing_secret: inbound_secret },
          scopes: granted
        }
        response = Client.call(:post, origin, "#{BASE_PATH}/pair", allow_private: allow_private, body: request)
        unless response.status == 201
          raise Failed, refusal(response, "pair")
        end

        reply = response.json
        unless reply.is_a?(Hash) && Contract.valid?("pair-response", reply)
          raise Failed, "The app at #{origin} answered, but not with a link/v1 pairing reply."
        end
        peer = reply["peer"]
        if peer["instance_id"] == LinkIdentity.instance_id
          raise Failed, "That address is this install. Pair with another app."
        end
        if discovery["instance_id"] && discovery["instance_id"] != peer["instance_id"]
          raise Failed, "The app at #{origin} changed identity while pairing. Try again."
        end

        server_origin = peer["server_origin"].presence || (origin == peer["origin"] ? nil : origin)
        connection = LinkConnection.create!(
          public_id: Tokens.connection_id, role: "initiator",
          peer_app: peer["app"], peer_version: peer["version"], peer_instance_id: peer["instance_id"],
          peer_origin: peer["origin"], peer_server_origin: server_origin, peer_receives_push: peer["receives_push"],
          local_origin: local_origin, local_server_origin: local_server_origin.presence, local_receives_push: receives_push,
          status: "active", inbound_token: inbound_token, inbound_signing_secret: inbound_secret,
          outbound_token: reply.dig("credentials", "token"),
          outbound_signing_secret: reply.dig("credentials", "signing_secret"),
          scopes_granted_to_peer: granted, scopes_granted_by_peer: Link.scope_list(reply["scopes"]),
          allow_private: allow_private, created_by: by
        )
        confirm(connection)
        connection
      rescue Origin::Invalid => e
        raise Failed, e.message
      rescue Client::Failure => e
        raise Failed, e.message
      end

      def fetch_discovery(origin, allow_private)
        response = Client.call(:get, origin, DISCOVERY_PATH, allow_private: allow_private)
        document = response.json
        unless response.success? && document.is_a?(Hash)
          raise Failed, "No app answered at #{origin}#{DISCOVERY_PATH} (HTTP #{response.status})."
        end
        unless document["protocol"] == PROTOCOL
          raise Failed, "The app at #{origin} does not speak link/v1."
        end
        unless Contract.valid?("discovery", document)
          raise Failed, "The app at #{origin} sent a discovery document that does not match link/v1."
        end
        document
      end

      # GET /connection with the new credentials; both sides are active.
      def confirm(connection)
        response = connection.call_peer(:get, "/connection")
        return if response.success? && Contract.valid?("connection", response.json || {})

        connection.record_error!("#{connection.peer_name} did not confirm the new connection (#{response.error_code || "HTTP #{response.status}"}).")
      rescue Client::Failure => e
        connection.record_error!(e.message)
      end

      def local_identity(origin, server_origin, receives_push)
        identity = { app: APP, version: Link.version, instance_id: LinkIdentity.instance_id, origin: origin }
        identity[:server_origin] = server_origin if server_origin.present?
        identity[:receives_push] = receives_push ? true : false
        identity
      end

      def refusal(response, _what)
        message = response.json.is_a?(Hash) ? response.json.dig("error", "message").to_s.gsub(/[[:cntrl:]]/, " ").truncate(200) : nil
        case response.error_code
        when "pairing_code_invalid" then "The other app did not accept that pairing code. Ask its owner for a new one (codes last 10 minutes and work once)."
        when "address_not_allowed" then "The other app's pairing code does not allow this install's address. Ask its owner to allow private addresses."
        when "rate_limited" then "Too many pairing attempts. Wait a minute and try again."
        else "The other app refused to pair#{message.present? ? ": #{message}" : " (HTTP #{response.status})"}."
        end
      end
    end
  end
end
