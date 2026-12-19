module LinkApi
  # GET /.well-known/lipford-dutch.json (SPEC §4): public, no PII. Served
  # while public discovery is on, or while a connection exists or a pairing
  # code is outstanding.
  class DiscoveryController < BaseController
    skip_before_action :authenticate_link_connection!

    def show
      unless Rapport::Settings.public_discovery? || LinkConnection.not_revoked.exists? || LinkPairingCode.outstanding.exists?
        raise Rapport::Link::Error.new("not_found", "Not found.")
      end

      expires_in 5.minutes, public: true
      render_document({
        protocol: Rapport::Link::PROTOCOL,
        app: Rapport::Link::APP,
        version: Rapport::Link.version,
        instance_id: LinkIdentity.instance_id,
        endpoints: { link: Rapport::Link::BASE_PATH, mcp: "/mcp" }
      })
    end
  end
end
