# Reads each active connection's pull feed (SPEC §8.3): the main path when
# this install does not take pushes, and gap recovery after downtime
# otherwise. Pulled events are deduplicated with pushed ones by id. Also
# prunes the outbox past its retention.
class LinkPullJob < ApplicationJob
  queue_as :default

  MAX_PAGES = 10

  def perform(connection_id = nil)
    LinkOutboxEvent.prune! unless connection_id
    scope = LinkConnection.active
    scope = scope.where(id: connection_id) if connection_id
    scope.find_each do |connection|
      next unless connection.granted_by_peer?("events:read")

      pull(connection)
    end
  end

  private
    def pull(connection)
      MAX_PAGES.times do
        query = { limit: 100 }
        query[:after] = connection.pull_cursor if connection.pull_cursor.present?
        response = connection.call_peer(:get, "/events?#{query.to_query}")
        if response.status == 410
          connection.update!(pull_cursor: nil)
          connection.linked_records.update_all(preview_fetched_at: nil, preview_attempted_at: nil)
          next
        end
        page = response.json
        unless response.status == 200 && page.is_a?(Hash) && Rapport::Link::Contract.valid?("events-page", page)
          connection.record_error!("#{connection.peer_name}'s event feed answered #{response.error_code || "HTTP #{response.status}"}.")
          return
        end

        page["events"].each do |event|
          Rapport::Link::Inbound.check!(connection, event)
          Rapport::Link::Inbound.record(connection, event, JSON.generate(event), via: "pull")
        rescue Rapport::Link::Error => e
          Rails.logger.warn("[link] skipped pulled event #{event['id']}: #{e.message}")
        end
        connection.update!(pull_cursor: page["next_cursor"], last_pulled_at: Time.current) if page["next_cursor"]
        break unless page["has_more"]
      end
    rescue Rapport::Link::Client::Failure => e
      connection.record_error!(e.message)
    end
end
