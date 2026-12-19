module LinkApi
  # POST /api/link/v1/previews (SPEC §7), scope previews:read.
  class PreviewsController < BaseController
    def create
      require_scope!("previews:read")
      render_document Rapport::Link::Previews.respond(link_connection, body_document)
    end
  end
end
