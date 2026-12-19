# Pushes a connection's due outbox events to the peer, one signed event per
# request (SPEC §8.2): Standard Webhooks headers over the stored body, a fresh
# webhook-timestamp per attempt, retries at 1 m, 5 m, 30 m, 2 h, 6 h and 12 h,
# Retry-After honoured on 429 and 503, no retry after 400, 401 or 403.
class LinkDeliveryJob < ApplicationJob
  queue_as :default

  BATCH = 100

  def perform(connection_id)
    connection = LinkConnection.find_by(id: connection_id)
    return unless connection&.active? && connection.pushes?

    connection.outbox_events.due.order(:id).limit(BATCH).each do |event|
      break unless connection.reload.active?
      break unless deliver(connection, event)
    end

    reschedule(connection)
  end

  private
    # true to go on with the next event, false to stop for now.
    def deliver(connection, event)
      secret = connection.outbound_signing_secret
      unless secret
        connection.record_error!("This connection's credentials cannot be read; pair again.")
        return false
      end

      headers = Rapport::Link::Signature.headers(secret: secret, id: event.event_id, body: event.body)
      response = connection.call_peer(:post, "/events", body: event.body, headers: headers)
      if response.success?
        event.update!(delivery_state: "delivered", delivered_at: Time.current, attempts: event.attempts + 1,
          last_status: response.status, last_error: nil, next_attempt_at: nil)
        connection.update_columns(consecutive_dead_deliveries: 0) if connection.consecutive_dead_deliveries.positive?
        true
      elsif [ 400, 401, 403 ].include?(response.status)
        dead!(connection, event, response.status, "#{connection.peer_name} refused the event (#{response.error_code || "HTTP #{response.status}"}).")
        true
      else
        retry_later!(connection, event, response.status, "#{connection.peer_name} answered HTTP #{response.status}.",
          ([ 429, 503 ].include?(response.status) ? response.retry_after : nil))
        false
      end
    rescue Rapport::Link::Client::Failure => e
      return false if e.kind == :inactive

      retry_later!(connection, event, nil, e.message, nil)
      false
    end

    def retry_later!(connection, event, status, message, retry_after)
      attempts = event.attempts + 1
      schedule = LinkOutboxEvent::RETRY_SCHEDULE
      if attempts > schedule.size
        dead!(connection, event, status, message, attempts: attempts)
      else
        wait = retry_after ? [ retry_after.seconds, schedule[attempts - 1] ].max : schedule[attempts - 1]
        event.update!(attempts: attempts, last_status: status, last_error: message.truncate(500), next_attempt_at: Time.current + wait)
        connection.record_error!(message)
      end
    end

    # The event stays on the pull feed; the owner sees the error.
    def dead!(connection, event, status, message, attempts: event.attempts + 1)
      event.update!(delivery_state: "dead", attempts: attempts, last_status: status, last_error: message.truncate(500), next_attempt_at: nil)
      connection.record_error!(message)
      connection.record_dead_delivery!
    end

    def reschedule(connection)
      return unless connection.reload.active?

      if connection.outbox_events.due.exists?
        self.class.perform_later(connection.id)
      elsif (next_at = connection.outbox_events.where(delivery_state: "pending").minimum(:next_attempt_at))
        self.class.set(wait_until: next_at).perform_later(connection.id)
      end
    end
end
