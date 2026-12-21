module Rapport
  module Reports
    # The numbers behind the Reports page for one pipeline over a period: the
    # open pipeline by stage and its weighted forecast, when it should close,
    # how deals move through the stages, deals won and lost by month, why deals
    # were lost, and how much each member logged. Archived deals are left out,
    # as they are from every list. owner: one member's deals and activity only.
    class Summary
      RANGES = {
        "30d" => "Last 30 days",
        "90d" => "Last 90 days",
        "12m" => "Last 12 months",
        "all" => "All time"
      }.freeze
      DEFAULT_RANGE = "90d"
      # All time shows at most this many months, the latest ones.
      MAX_MONTHS = 24

      # The forecast by close month looks this many months ahead.
      FORECAST_MONTHS = 6

      ForecastRow = Data.define(:key, :label, :count, :value, :weighted)
      # reached: deals that came into the stage in the period; moved_on: those
      # that have since gone to a later stage or been won; seconds: how long a
      # stay that ended in the period lasted on average, nil when none did.
      ConversionRow = Data.define(:stage, :reached, :moved_on, :rate, :seconds)
      StageRow = Data.define(:stage, :count, :value, :share, :weighted)
      MonthRow = Data.define(:month, :won_count, :won_value, :lost_count, :lost_value)
      ReasonRow = Data.define(:reason, :count, :value)
      MemberRow = Data.define(:name, :counts, :total)
      NO_REASON = "No reason given".freeze

      def self.normalize_range(range)
        RANGES.key?(range.to_s) ? range.to_s : DEFAULT_RANGE
      end

      attr_reader :pipeline, :range, :today, :owner

      def initialize(pipeline:, range: DEFAULT_RANGE, today: Time.zone.today, owner: nil)
        @pipeline = pipeline
        @range = self.class.normalize_range(range)
        @today = today
        @owner = owner
      end

      def range_label
        RANGES.fetch(@range)
      end

      # The first moment of the period, or nil for all time.
      def period_start
        case @range
        when "30d" then (@today - 29).beginning_of_day
        when "90d" then (@today - 89).beginning_of_day
        when "12m" then @today.beginning_of_month.prev_month(11).beginning_of_day
        end
      end

      def period_end
        @today.end_of_day
      end

      def period
        period_start ? (period_start..period_end) : (..period_end)
      end

      # Open pipeline

      def open_count
        stage_rows.sum(&:count)
      end

      def open_value
        stage_rows.sum(BigDecimal("0"), &:value)
      end

      # Each stage's value times its probability; a stage without one counts in full.
      def weighted_value
        stage_rows.sum(BigDecimal("0"), &:weighted)
      end

      # Open stages holding deals but no probability, so counted at 100%.
      def unweighted_stages
        stage_rows.select { |row| row.count.positive? && row.stage.probability.nil? }.map(&:stage)
      end

      def probabilities_set?
        stages.any? { |stage| !stage.probability.nil? }
      end

      # One row per stage, in order; a hidden stage only while it holds deals.
      def stage_rows
        @stage_rows ||= begin
          totals = open_deals.group(:stage_id).pluck(:stage_id, Arel.sql("COUNT(*)"), Arel.sql("COALESCE(SUM(value), 0)"))
            .to_h { |id, count, value| [ id, [ count.to_i, BigDecimal(value.to_s) ] ] }
          total_value = totals.values.sum(BigDecimal("0")) { |_count, value| value }
          stages.filter_map do |stage|
            count, value = totals.fetch(stage.id, [ 0, BigDecimal("0") ])
            next if stage.hidden? && count.zero?

            share = total_value.positive? ? (value / total_value).to_f : 0.0
            weighted = value * (stage.probability || 100) / 100
            StageRow.new(stage: stage, count: count, value: value, share: share, weighted: weighted)
          end
        end
      end

      # The open pipeline by the month each deal should close: what is past its
      # date, each coming month, what is later, and what has no date.
      def forecast_rows
        @forecast_rows ||= begin
          months = Array.new(FORECAST_MONTHS) { |i| @today.beginning_of_month.next_month(i) }
          chances = stages.to_h { |stage| [ stage.id, stage.probability || 100 ] }
          deals = open_deals.pluck(:expected_close_on, :stage_id, :value).map do |date, stage_id, value|
            value = BigDecimal(value.to_s)
            [ forecast_key(date, months), value, value * chances.fetch(stage_id, 100) / 100 ]
          end
          by_key = deals.group_by(&:first)
          rows = [ [ :past, "Past its date" ], *months.map { |m| [ m, m.strftime("%b %Y") ] }, [ :later, "Later" ], [ :none, "No date" ] ]
          rows.filter_map do |key, label|
            found = by_key.fetch(key, [])
            # The months ahead are always shown; the others only with deals.
            next if found.empty? && key.is_a?(Symbol)

            ForecastRow.new(key: key, label: label, count: found.size,
              value: found.sum(BigDecimal("0")) { |row| row[1] }, weighted: found.sum(BigDecimal("0")) { |row| row[2] })
          end
        end
      end

      def forecast_dated?
        forecast_rows.any? { |row| row.key != :none && row.count.positive? }
      end

      # Through the stages

      # One row per stage in order, read from each deal's stage history
      # (DealStageChange), which keeps stages by id: renaming one changes nothing.
      def conversion_rows
        @conversion_rows ||= begin
          stays = stage_stays
          stages.filter_map do |stage|
            here = stays.select { |stay| stay[:stage_id] == stage.id }
            reached = here.select { |stay| period.cover?(stay[:entered]) }.uniq { |stay| stay[:deal_id] }
            moved_on = reached.count { |stay| stay[:moved_on] }
            lengths = here.filter_map { |stay| stay[:left] - stay[:entered] if stay[:left] && period.cover?(stay[:left]) }
            next if stage.hidden? && reached.empty? && lengths.empty?

            ConversionRow.new(stage: stage, reached: reached.size, moved_on: moved_on,
              rate: (moved_on.fdiv(reached.size) if reached.any?),
              seconds: (lengths.sum / lengths.size if lengths.any?))
          end
        end
      end

      def conversion_any?
        conversion_rows.any? { |row| row.reached.positive? || row.seconds }
      end

      # Won and lost in the period

      def won_count = closed_in_period.count { |row| row[:status] == "won" }
      def lost_count = closed_in_period.count { |row| row[:status] == "lost" }
      def won_value = closed_in_period.select { |row| row[:status] == "won" }.sum(BigDecimal("0")) { |row| row[:value] }
      def lost_value = closed_in_period.select { |row| row[:status] == "lost" }.sum(BigDecimal("0")) { |row| row[:value] }

      # Won as a share of deals closed in the period, 0.0 to 1.0, or nil when none closed.
      def win_rate
        closed = won_count + lost_count
        closed.zero? ? nil : won_count.fdiv(closed)
      end

      # Every month of the period, oldest first, with what was won and lost in it.
      def month_rows
        @month_rows ||= months.map do |month|
          rows = closed_in_period.select { |row| row[:month] == month }
          won = rows.select { |row| row[:status] == "won" }
          lost = rows.select { |row| row[:status] == "lost" }
          MonthRow.new(month: month, won_count: won.size, won_value: won.sum(BigDecimal("0")) { |r| r[:value] },
            lost_count: lost.size, lost_value: lost.sum(BigDecimal("0")) { |r| r[:value] })
        end
      end

      # True when all time reaches back further than the months shown.
      def months_truncated?
        months
        @months_truncated
      end

      # Lost reasons, most common first; reasons differing only in case are one.
      def lost_reasons
        @lost_reasons ||= closed_in_period.select { |row| row[:status] == "lost" }
          .group_by { |row| row[:reason].to_s.strip.downcase }
          .map do |_key, rows|
            ReasonRow.new(reason: rows.first[:reason].to_s.strip.presence || NO_REASON, count: rows.size,
              value: rows.sum(BigDecimal("0")) { |r| r[:value] })
          end
          .sort_by { |row| [ -row.count, -row.value, row.reason.downcase ] }
      end

      # Activity

      # Calls, notes, meetings and messages logged in the period on any record,
      # by member; entries the app wrote itself (stage moves) are left out.
      def member_rows
        @member_rows ||= begin
          activities = Activity.where(system_entry: false, occurred_at: period)
          activities = activities.where(user_id: @owner.id) if @owner
          counts = activities.group(:user_id, :kind).count
          names = User.where(id: counts.keys.map(&:first).compact).pluck(:id, :name).to_h
          by_user = counts.each_with_object(Hash.new { |h, k| h[k] = Hash.new(0) }) do |((user_id, kind), count), acc|
            acc[user_id][kind] += count
          end
          by_user.map do |user_id, kinds|
            MemberRow.new(name: names[user_id] || "No member", counts: kinds, total: kinds.values.sum)
          end.sort_by { |row| [ -row.total, row.name.downcase ] }
        end
      end

      def activity_total
        member_rows.sum(&:total)
      end

      private
        def stages
          @stages ||= @pipeline ? @pipeline.stages.to_a : []
        end

        def deals
          return Deal.none unless @pipeline

          scope = Deal.active.where(pipeline_id: @pipeline.id)
          @owner ? scope.where(owner_id: @owner.id) : scope
        end

        def open_deals
          deals.open
        end

        def forecast_key(date, months)
          if date.nil? then :none
          elsif date < @today then :past
          elsif months.include?(date.beginning_of_month) then date.beginning_of_month
          else :later
          end
        end

        # Every stay of a deal in a stage of this pipeline: when it came in,
        # when it left (or closed there; nil while it is still there), and
        # whether it has since gone further: to a later stage, or won.
        def stage_stays
          positions = stages.each_with_index.to_h { |stage, index| [ stage.id, index ] }
          outcomes = deals.pluck(:id, :status, :closed_at).to_h { |id, status, closed_at| [ id, [ status, closed_at ] ] }
          changes = DealStageChange.where(deal_id: deals.select(:id)).in_order.pluck(:deal_id, :to_stage_id, :changed_at)
          changes.group_by(&:first).flat_map do |deal_id, steps|
            status, closed_at = outcomes.fetch(deal_id)
            steps.each_with_index.filter_map do |(_, stage_id, entered), index|
              next unless positions.key?(stage_id)

              later = steps.drop(index + 1)
              furthest = later.filter_map { |step| positions[step[1]] }.max
              # An import may date a closing before the deal reached rapport.
              left = later.any? ? later.first[2] : ([ closed_at, entered ].max if closed_at)
              { deal_id: deal_id, stage_id: stage_id, entered: entered, left: left,
                moved_on: status == "won" || (furthest.present? && furthest > positions[stage_id]) }
            end
          end
        end

        def closed_in_period
          @closed_in_period ||= deals.where(status: %w[won lost]).where(closed_at: period)
            .pluck(:status, :value, :closed_at, :lost_reason)
            .map do |status, value, closed_at, reason|
              { status: status, value: BigDecimal(value.to_s), month: closed_at.in_time_zone.to_date.beginning_of_month, reason: reason }
            end
        end

        def months
          @months ||= begin
            first = period_start&.to_date&.beginning_of_month ||
              closed_in_period.map { |row| row[:month] }.min ||
              @today.beginning_of_month
            last = @today.beginning_of_month
            list = []
            month = first
            while month <= last
              list << month
              month = month.next_month
            end
            @months_truncated = list.size > MAX_MONTHS
            list.last(MAX_MONTHS)
          end
        end
    end
  end
end
