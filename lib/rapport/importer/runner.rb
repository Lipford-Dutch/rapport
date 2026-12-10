module Rapport
  module Importer
    # Writes rows through the models so every validation applies. Rows are
    # matched to existing records by Matcher, so a repeat import updates
    # instead of making copies. Batch plan: one transaction per BATCH_SIZE rows and a
    # savepoint per row, so a bad row rolls back alone and is reported with its
    # line number while the good rows around it are kept.
    class Runner
      BATCH_SIZE = 100

      # match_existing: false matches by external_id alone.
      def initialize(file, mapping, user: nil, move_deals: true, match_existing: true)
        @file = file
        @builder = RowBuilder.new(mapping, rows: file.rows, user: user, move_deals: move_deals, match_existing: match_existing)
      end

      def call
        report = Report.new
        @file.rows.each_slice(BATCH_SIZE) do |batch|
          saved = []
          Rapport::Search.deferring do
            DomainEvent.suppress do
              ActiveRecord::Base.transaction do
                @builder.preload(batch)
                batch.each { |row| write(row, report, saved) }
              end
            end
          end
          Rapport::Search.index_all(saved)
        end
        report
      end

      private
        def write(row, report, saved)
          built = @builder.build(row)
          return report.add(row.line, :error, built.messages) if built.messages.any?

          record = built.record
          if record.persisted? && record.valid? && @builder.unchanged?(built)
            return report.add(row.line, :unchanged, matched_by: built.matched_by)
          end

          new_company = record.respond_to?(:company) && record.company&.new_record?
          ActiveRecord::Base.transaction(requires_new: true) do
            record.save!
            built.outcome&.apply(record, by: @builder.user || record.try(:owner))
          end
          saved << record
          saved << record.company if new_company
          report.add(row.line, built.action, matched_by: built.matched_by)
        rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique, ActiveRecord::InvalidForeignKey => e
          @builder.reset_cache
          messages = e.respond_to?(:record) && e.record ? e.record.errors.full_messages : [ e.message.lines.first.strip ]
          report.add(row.line, :error, messages.presence || [ "could not be saved" ])
        end
    end
  end
end
