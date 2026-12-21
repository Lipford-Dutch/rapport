module Api
  module V1
    # Cursor-based pull feed for append-only DomainEvents.
    # GET /api/v1/events?since_id=&types=&limit=
    class EventsController < BaseController
      DEFAULT_LIMIT = 50
      MAX_LIMIT = 200

      def index
        limit = params[:limit].present? ? params[:limit].to_i : DEFAULT_LIMIT
        limit = limit.clamp(1, MAX_LIMIT)

        scope = DomainEvent.ordered
        since_id = if params[:since_id].present?
          parsed = parse_since_id(params[:since_id])
          scope = scope.since(parsed)
          parsed
        else
          0
        end
        if params[:types].present?
          scope = scope.matching_types(params[:types])
        end

        fetched = scope.limit(limit + 1).to_a
        has_more = fetched.size > limit
        events = fetched.first(limit)
        next_since_id = events.last&.id || since_id

        render json: {
          epoch: Rapport::Api.events_epoch,
          data: events.map(&:to_cli_hash),
          pagination: {
            limit: limit,
            next_since_id: next_since_id,
            has_more: has_more
          }
        }
      end

      private
        def parse_since_id(raw)
          str = raw.to_s.strip
          unless /\A\d+\z/.match?(str)
            raise Rapport::Records::ValidationError.new("since_id must be a non-negative integer")
          end

          str.to_i
        end
    end
  end
end
