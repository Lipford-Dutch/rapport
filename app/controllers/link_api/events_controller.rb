module LinkApi
  # Events (SPEC §8): POST pushes one signed event (scope events:write);
  # GET is the pull feed of what Rapport sends this peer (scope events:read).
  class EventsController < BaseController
    DEFAULT_LIMIT = 50

    def create
      require_scope!("events:write")
      Rapport::Link::Inbound.receive_push(link_connection, raw_body: request.raw_post.to_s, headers: {
        "webhook-id" => request.headers["webhook-id"],
        "webhook-timestamp" => request.headers["webhook-timestamp"],
        "webhook-signature" => request.headers["webhook-signature"]
      })
      head :ok
    end

    def index
      require_scope!("events:read")
      limit = parse_limit
      after_id = parse_cursor(params[:after])
      scope = link_connection.outbox_events.order(:id)
      scope = scope.where("id > ?", after_id) if after_id
      rows = scope.limit(limit + 1).to_a
      has_more = rows.size > limit
      rows = rows.first(limit)

      next_cursor = rows.last ? cursor_for(rows.last) : params[:after].presence
      render_document({
        protocol: Rapport::Link::PROTOCOL,
        events: rows.map(&:document),
        next_cursor: next_cursor,
        has_more: has_more
      })
    end

    private
      def parse_limit
        raw = params[:limit].to_s
        return DEFAULT_LIMIT if raw.empty?
        unless raw.match?(/\A\d{1,3}\z/) && raw.to_i.between?(1, 100)
          raise Rapport::Link::Error.new("invalid_request", "limit must be between 1 and 100.")
        end

        raw.to_i
      end

      # A cursor is "<outbox id>.<unix time it was written>"; one older than
      # the outbox's retention is 410 cursor_expired.
      def parse_cursor(raw)
        return nil if raw.blank?

        match = raw.to_s.match(/\A(\d{1,18})\.(\d{1,12})\z/)
        raise Rapport::Link::Error.new("invalid_request", "That cursor is not one this install gave out.") unless match
        if Time.at(match[2].to_i) < LinkOutboxEvent::RETENTION.ago
          raise Rapport::Link::Error.new("cursor_expired", "That cursor is older than the 14-day retention; start again without after.")
        end

        match[1].to_i
      end

      def cursor_for(event)
        "#{event.id}.#{event.created_at.to_i}"
      end
  end
end
