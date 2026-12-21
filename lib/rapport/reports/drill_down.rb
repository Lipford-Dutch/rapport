module Rapport
  module Reports
    # The deals list behind a report row, as query parameters for deals_path:
    # the pipeline, open/won/lost, and filters in the list's own grammar
    # (f[]=field|op|value). The list then counts exactly the deals the row
    # counts. Dates bound a whole day in the app's zone: "gt" a day means from
    # the next one, "lt" a day before it.
    class DrillDown
      # owner_filter: "owner|eq|@me", "owner_email|eq|<email>" or nil.
      def initialize(summary, owner_filter: nil)
        @summary = summary
        @owner_filter = owner_filter
      end

      # Every open deal in the report.
      def open
        params("open")
      end

      def stage(row)
        params("open", "stage|eq|#{row.stage.key}")
      end

      def forecast(row)
        today = @summary.today
        case row.key
        when :past then params("open", "expected_close_on|lt|#{today.iso8601}")
        when :none then params("open", "expected_close_on|is_empty")
        when :later
          last = @summary.forecast_rows.map(&:key).grep(Date).max || today.beginning_of_month
          params("open", "expected_close_on|gt|#{last.end_of_month.iso8601}")
        else
          from = [ row.key, today ].max
          params("open", "expected_close_on|gt|#{(from - 1).iso8601}", "expected_close_on|lt|#{row.key.next_month.iso8601}")
        end
      end

      # status: "won" or "lost".
      def month(row, status)
        from = [ row.month, period_first_day ].compact.max
        params(status, "closed_at|gt|#{(from - 1).iso8601}", "closed_at|lt|#{row.month.next_month.iso8601}")
      end

      # Won or lost in the whole period.
      def closed(status)
        params(status, *period_filter)
      end

      def reason(row)
        reason = row.reason == Summary::NO_REASON ? "lost_reason|is_empty" : "lost_reason|eq|#{row.reason}"
        params("lost", reason, *period_filter)
      end

      private
        def params(view, *filters)
          { pipeline: @summary.pipeline.key, view: view, f: [ *filters, @owner_filter ].compact }
        end

        def period_first_day
          @summary.period_start&.to_date
        end

        def period_filter
          period_first_day ? [ "closed_at|gt|#{(period_first_day - 1).iso8601}" ] : []
        end
    end
  end
end
