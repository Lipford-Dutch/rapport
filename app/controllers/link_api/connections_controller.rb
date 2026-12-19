module LinkApi
  # GET and DELETE /api/link/v1/connection (SPEC §6.1): any scope, and they
  # work while paused so the peer can show why. DELETE revokes, idempotently.
  class ConnectionsController < BaseController
    def show
      render_document link_connection.to_link_document
    end

    def destroy
      render_document link_connection.revoke_by_peer!.to_link_document
    end

    private
      def allow_paused? = true
      def allow_revoked? = action_name == "destroy"
  end
end
