module Rapport
  module Packs
    # Loads a pack's sample/*.csv files. Companies, contacts and deals go
    # through Rapport::Importer (matching by external_id alone so loading twice
    # makes no duplicates); newly created deals walk through earlier stages via
    # Deal#move_to! so Reports shows real stage conversion; tasks.csv and
    # activities.csv add open tasks and timeline entries idempotently.
    # Relative dates (today, today+N, today-N) are resolved here for sample
    # files only, never in normal CSV imports.
    class SampleLoader
      class Error < StandardError; end

      RELATIVE_DATE = /\Atoday(?:([+-])(\d+))?\z/
      ResolvedCsv = Data.define(:headers, :rows)
      RECORD_FILES = [
        [ "companies.csv", :companies ],
        [ "contacts.csv", :contacts ],
        [ "deals.csv", :deals ]
      ].freeze

      def self.load(pack, owner: nil)
        new(pack, owner: owner).load
      end

      def self.resolve_date(value, today: Date.current)
        return value unless value.is_a?(String)

        match = RELATIVE_DATE.match(value)
        return value unless match

        offset = match[2].to_i
        date = match[1] == "-" ? today - offset : today + offset
        date.iso8601
      end

      def initialize(pack, owner: nil)
        @pack = pack
        @owner = owner || Current.user || User.order(:id).first
        @today = Date.current
      end

      # Counts of rows created or updated per file.
      def load
        counts = { companies: 0, contacts: 0, deals: 0, tasks: 0, activities: 0 }
        return counts unless @pack.samples.is_a?(Hash)

        RECORD_FILES.each do |filename, key|
          entry = @pack.samples[filename]
          next unless entry
          # A deal needs an owner; say so rather than leave the deals out without a word.
          raise Error, "#{entry['file']}: sample deals need a member to own them; add one (bin/rapport user add) and install with --sample again" if key == :deals && @owner.nil?

          counts[key] = key == :deals ? load_deals(entry) : load_records(entry, Schema::SAMPLE_FILE_MAP.fetch(filename))
          own_samples(Schema::SAMPLE_FILE_MAP.fetch(filename), entry) if %i[companies contacts].include?(key)
        end

        counts[:tasks] = load_tasks(@pack.samples["tasks.csv"]) if @pack.samples["tasks.csv"]
        counts[:activities] = load_activities(@pack.samples["activities.csv"]) if @pack.samples["activities.csv"]
        counts
      end

      private
        # Sample contacts and companies belong to the member installing them,
        # as the sample deals do, so "My contacts" shows something.
        def own_samples(record_type, entry)
          return unless @owner

          ids = read_csv(entry).rows.filter_map { |row| row.values["external_id"].presence }
          Rapport::Views::Query.model_for(record_type).where(external_id: ids, owner_id: nil).update_all(owner_id: @owner.id)
        end

        def read_csv(entry)
          raw = entry["csv"] || Rapport::Importer::CsvFile.read(File.join(@pack.dir.to_s, entry["file"]))
          rows = raw.rows.map do |row|
            resolved = row.values.transform_values { |v| self.class.resolve_date(v, today: @today) }
            Rapport::Importer::CsvFile::Row.new(line: row.line, values: resolved)
          end
          ResolvedCsv.new(headers: raw.headers, rows: rows)
        end

        def load_records(entry, record_type, csv: nil)
          csv ||= read_csv(entry)
          mapping = Rapport::Importer::Mapping.guess(record_type, csv.headers)
          # A custom column whose field is retired (or not installed) is skipped, as a form would.
          unmapped = csv.headers.reject { |h| mapping.target_for(h) || h.start_with?("custom.") }
          raise Error, "#{entry['file']}: no #{record_type.downcase} field for column #{unmapped.join(', ')}" if unmapped.any?

          report = Rapport::Importer::Runner.new(csv, mapping, user: @owner, move_deals: false, match_existing: false).call
          raise Error, "#{entry['file']}: #{report.error_lines.join('; ')}" unless report.ok?

          report.created + report.updated
        end

        def load_deals(entry)
          csv = read_csv(entry)
          mapping = Rapport::Importer::Mapping.guess("Deal", csv.headers)
          staged_csv, replays = prepare_deal_stage_replays(csv, mapping)
          count = load_records(entry, "Deal", csv: staged_csv)
          replay_deal_stages(replays) if replays.any?
          count
        end

        # For newly created sample deals, start them in stage 0 and replay each
        # step through Deal#move_to! so Reports reads real stage history, then
        # spread the stage-change and system-activity timestamps across days.
        def prepare_deal_stage_replays(csv, mapping)
          ext_col = header_for(mapping, "external_id")
          stage_col = header_for(mapping, "stage")
          return [ csv, {} ] unless ext_col && stage_col

          pipe_col = header_for(mapping, "pipeline")
          status_col = header_for(mapping, "status")
          reason_col = header_for(mapping, "lost_reason")
          closed_col = header_for(mapping, "closed_on")
          start_col = csv.headers.find { |h| h.match?(/\Acustom\..*(?:received|opened|created)_on\z/) }

          ext_ids = csv.rows.filter_map { |r| r[ext_col].presence }
          existing = Deal.where(external_id: ext_ids).pluck(:external_id).to_set
          pipelines = Pipeline.active.includes(:stages).index_by(&:key)
          default_pipeline = Pipeline.current

          replays = {}
          rewritten = csv.rows.map do |row|
            ext_id = row[ext_col].presence
            next row if ext_id.nil? || existing.include?(ext_id)

            pipeline = pipe_col && row[pipe_col].present? ? pipelines[row[pipe_col]] : default_pipeline
            next row unless pipeline

            stages = pipeline.stages.to_a
            target_idx = stages.index { |s| s.key == row[stage_col] }
            next row unless target_idx

            messages = []
            outcome = Rapport::Importer::DealOutcome.read(
              status: status_col && row[status_col].presence,
              reason: reason_col && row[reason_col].presence,
              closed_on: closed_col && row[closed_col].presence,
              deal: Deal.new(status: "open"),
              messages: messages
            )
            next row if messages.any?

            start_date = parse_optional_date(start_col && row[start_col]) || (@today - 30)
            closed_date = parse_optional_date(closed_col && row[closed_col])
            end_date = closed_date && closed_date < @today ? closed_date : @today

            replays[ext_id] = {
              stages: target_idx.positive? ? stages[1..target_idx] : [],
              outcome: outcome,
              start_date: start_date,
              end_date: end_date
            }
            next row unless target_idx.positive?

            values = row.values.dup
            values[stage_col] = stages.first.key
            values[status_col] = nil if status_col
            values[reason_col] = nil if reason_col
            values[closed_col] = nil if closed_col
            Rapport::Importer::CsvFile::Row.new(line: row.line, values: values)
          end

          [ ResolvedCsv.new(headers: csv.headers, rows: rewritten), replays ]
        end

        def replay_deal_stages(replays)
          deals = Deal.where(external_id: replays.keys).index_by(&:external_id)
          DomainEvent.suppress do
            replays.each do |ext_id, plan|
              deal = deals[ext_id]
              next unless deal

              if plan[:stages].any?
                plan[:stages].each { |stage| deal.move_to!(stage, by: @owner) }
                plan[:outcome]&.apply(deal, by: @owner)
              end
              backdate_deal_history(deal, plan[:start_date], plan[:end_date])
            end
          end
        end

        # Spreads a newly created sample deal's stage changes and system
        # timeline entries evenly from start_date to end_date (oldest first)
        # so Reports shows multi-day stays and created_at agrees with history.
        def backdate_deal_history(deal, start_date, end_date)
          changes = deal.stage_changes.in_order.to_a
          return if changes.empty?

          effective_start = start_date < end_date ? start_date : end_date - [ changes.size, 1 ].max
          start_time = effective_start.in_time_zone.change(hour: 10)
          end_time = end_date.in_time_zone.change(hour: 10)

          times =
            if changes.size == 1
              [ start_time ]
            else
              span = end_time - start_time
              changes.each_index.map { |i| start_time + (span * i / (changes.size - 1)) }
            end

          changes.each_with_index do |change, i|
            DealStageChange.where(id: change.id).update_all(changed_at: times[i])
          end

          move_entries = Activity.where(subject: deal, system_entry: true).where("body LIKE 'Moved from %'").order(:id).to_a
          move_entries.each_with_index do |entry, i|
            ts = times[i + 1] || times.last
            Activity.where(id: entry.id).update_all(occurred_at: ts)
          end

          close_entries = Activity.where(subject: deal, system_entry: true).where("body LIKE 'Marked as %'").order(:id).to_a
          close_entries.each do |entry|
            Activity.where(id: entry.id).update_all(occurred_at: deal.closed_at || times.last)
          end

          Deal.where(id: deal.id).update_all(created_at: times.first)
        end

        def parse_optional_date(value)
          return nil if value.to_s.strip.empty?

          Date.iso8601(value.to_s.strip[0, 10])
        rescue Date::Error
          nil
        end

        def load_tasks(entry)
          raise Error, "#{entry['file']}: sample tasks need a member to own them; add one (bin/rapport user add) and install with --sample again" if @owner.nil?

          csv = read_csv(entry)
          created = []
          DomainEvent.suppress do
            Rapport::Search.deferring do
              csv.rows.each do |row|
                title = row["title"].to_s.strip
                due_on = parse_sample_date(entry["file"], row.line, "due_on", row["due_on"])
                subject = resolve_subject(entry["file"], row.line, row["subject_type"], row["subject_external_id"], required: false)
                next if Task.exists?(subject_type: subject&.class&.name, subject_id: subject&.id, title: title)

                created << Task.create!(
                  title: title,
                  due_on: due_on,
                  owner: @owner,
                  subject: subject,
                  template_key: row["template_key"].to_s.strip.presence
                )
              end
            end
          end
          Rapport::Search.index_all(created) if created.any?
          created.size
        end

        def load_activities(entry)
          raise Error, "#{entry['file']}: sample activities need a member; add one (bin/rapport user add) and install with --sample again" if @owner.nil?

          csv = read_csv(entry)
          created = []
          DomainEvent.suppress do
            Rapport::Search.deferring do
              csv.rows.each do |row|
                subject = resolve_subject(entry["file"], row.line, row["subject_type"], row["subject_external_id"], required: true)
                kind = row["kind"].to_s.strip
                body = row["body"].to_s.strip
                date = parse_sample_date(entry["file"], row.line, "occurred_on", row["occurred_on"])
                next if Activity.exists?(subject_type: subject.class.name, subject_id: subject.id, kind: kind, body: body, system_entry: false)

                created << Activity.create!(
                  subject: subject,
                  kind: kind,
                  body: body,
                  occurred_at: date.in_time_zone.change(hour: 12),
                  user: @owner
                )
              end
            end
          end
          Rapport::Search.index_all(created) if created.any?
          created.size
        end

        def resolve_subject(file, line, type, ext_id, required:)
          type = type.to_s.strip
          ext_id = ext_id.to_s.strip
          return nil if type.empty? && ext_id.empty? && !required

          model = case type
          when "Contact" then Contact
          when "Company" then Company
          when "Deal" then Deal
          else raise Error, "#{file}: line #{line}: unknown subject_type #{type.inspect}"
          end
          record = model.find_by(external_id: ext_id)
          raise Error, "#{file}: line #{line}: no #{type.downcase} has external_id #{ext_id}" unless record

          record
        end

        def parse_sample_date(file, line, column, value)
          Date.iso8601(value.to_s.strip)
        rescue Date::Error
          raise Error, "#{file}: line #{line}: #{column} must be a date (YYYY-MM-DD) or today±N, not #{value.inspect}"
        end

        def header_for(mapping, target)
          mapping.columns.key(target)
        end
    end
  end
end
