require "csv"

module Rapport
  module Reports
    # The Reports page's tables as CSV, each row as the page shows it: amounts
    # in the workspace currency, shares as percentages. A cell a spreadsheet
    # would run as a formula is prefixed with ', as in record exports.
    class Tables
      KINDS = { "call" => "Calls", "note" => "Notes", "meeting" => "Meetings", "message" => "Messages" }.freeze

      # 0.4567 reads "46%"; nil reads as a dash.
      def self.percent(fraction)
        fraction.nil? ? "—" : "#{(fraction * 100).round}%"
      end

      # "under an hour", "5 hours", "1 day", "4.2 days"; nil reads as a dash.
      def self.duration(seconds)
        return "—" if seconds.nil?
        return "under an hour" if seconds < 3600

        hours = (seconds / 3600).floor
        return "#{hours} #{hours == 1 ? 'hour' : 'hours'}" if seconds < 86_400

        days = (seconds / 86_400.0).round(1)
        days == days.to_i ? "#{days.to_i} #{days.to_i == 1 ? 'day' : 'days'}" : "#{days} days"
      end

      def initialize(summary, code: Rapport::Money.code)
        @summary = summary
        @code = code
      end

      def keys = %w[stages forecast conversion months reasons activity]

      def csv(key)
        header, *rows = public_send(key)
        CSV.generate do |out|
          out << header
          rows.each { |row| out << row.map { |cell| Rapport::Importer::Export.escape(cell) } }
        end
      end

      def stages
        [ [ "Stage", "Deals", "Value", "Share", "Probability" ],
          *@summary.stage_rows.map do |row|
            [ row.stage.name, row.count, money(row.value), self.class.percent(row.share),
              row.stage.probability.nil? ? "—" : "#{row.stage.probability}%" ]
          end ]
      end

      def forecast
        weighted = @summary.probabilities_set?
        [ [ "Expected close", "Deals", "Value", *("Weighted" if weighted) ],
          *@summary.forecast_rows.map do |row|
            [ row.label, row.count, money(row.value), *(money(row.weighted) if weighted) ]
          end ]
      end

      def conversion
        [ [ "Stage", "Reached", "Moved on", "Conversion", "Average stay" ],
          *@summary.conversion_rows.map do |row|
            [ row.stage.name, row.reached, row.moved_on, self.class.percent(row.rate), self.class.duration(row.seconds) ]
          end ]
      end

      def months
        [ [ "Month", "Won", "Won value", "Lost", "Lost value" ],
          *@summary.month_rows.map do |row|
            [ row.month.strftime("%b %Y"), row.won_count, money(row.won_value, precision: 0),
              row.lost_count, money(row.lost_value, precision: 0) ]
          end ]
      end

      def reasons
        [ [ "Reason", "Deals", "Value lost" ],
          *@summary.lost_reasons.map { |row| [ row.reason, row.count, money(row.value) ] } ]
      end

      def activity
        [ [ "Member", *KINDS.values, "Total" ],
          *@summary.member_rows.map { |row| [ row.name, *KINDS.keys.map { |kind| row.counts[kind] }, row.total ] } ]
      end

      private
        def money(amount, precision: nil)
          Rapport::Money.format(amount, code: @code, precision: precision)
        end
    end
  end
end
