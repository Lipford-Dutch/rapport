module Rapport
  module Importer
    # A deal row's optional status, lost_reason and closed_on, checked when the
    # row is read and applied after the deal is saved through win!, lose! and
    # reopen!, so the timeline records it as it would from the deal page.
    # Applying the same outcome twice changes nothing.
    class DealOutcome
      def self.read(status:, reason:, closed_on:, deal:, messages:)
        return nil unless status || reason || closed_on

        target = (status || deal.status).to_s.downcase
        date = closed_on && parse_date(closed_on)
        problem =
          if !Deal::STATUSES.include?(target) then "status must be open, won or lost, not #{status}"
          elsif target == "lost" && reason.nil? && deal.lost_reason.blank? then "a lost deal needs a lost_reason"
          elsif closed_on && date.nil? then "closed_on must be a date (YYYY-MM-DD), not #{closed_on}"
          elsif date && target == "open" then "closed_on needs a status of won or lost"
          end
        return new(target, reason, date) unless problem

        messages << problem
        nil
      end

      def self.parse_date(value)
        Date.iso8601(value.to_s.strip[0, 10])
      rescue Date::Error
        nil
      end

      def initialize(status, reason, closed_on)
        @status = status
        @reason = reason
        @closed_on = closed_on
      end

      # Whether applying this to the deal would change anything.
      def changes?(deal)
        status_changes?(deal) || (@closed_on.present? && deal.closed_at&.to_date != @closed_on)
      end

      def apply(deal, by:)
        if status_changes?(deal)
          reason = @reason || deal.lost_reason
          deal.reopen!(by: by) if deal.closed?
          case @status
          # A deal imported closed is history: no follow-up schedule starts.
          when "won" then deal.win!(by: by, start_schedules: false)
          when "lost" then deal.lose!(reason: reason, by: by, start_schedules: false)
          end
        end
        return unless @closed_on && deal.closed? && deal.closed_at&.to_date != @closed_on

        deal.update!(closed_at: @closed_on.in_time_zone.change(hour: 12))
      end

      private
        def status_changes?(deal)
          deal.status != @status || (@status == "lost" && @reason.present? && @reason != deal.lost_reason)
        end
    end
  end
end
