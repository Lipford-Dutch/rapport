# Tells the peer a connection was disconnected here (DELETE /connection), then
# destroys both credential sets. Best effort, retried for 24 hours (SPEC §6.2).
class LinkPeerRevokeJob < ApplicationJob
  queue_as :default

  RETRY_WAIT = 1.hour

  def perform(connection_id)
    connection = LinkConnection.find_by(id: connection_id)
    return unless connection&.revoked? && connection.peer_revoke_pending?

    told = begin
      response = connection.call_peer(:delete, "/connection", require_active: false)
      response.success? || response.status == 401
    rescue Rapport::Link::Client::Failure => e
      connection.record_error!(e.message)
      false
    end

    if told || connection.revoked_at < LinkConnection::PEER_REVOKE_WINDOW.ago
      connection.wipe_credentials!
    else
      self.class.set(wait: RETRY_WAIT).perform_later(connection.id)
    end
  end
end
