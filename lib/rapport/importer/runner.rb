module Rapport
  module Importer
    # Writes rows through the models so every validation applies. Rows are
    # matched by external_id, so a repeat import updates; rows without one
    # always create. Batch plan: one transaction per BATCH_SIZE rows and a
    # savepoint per row, so a bad row rolls back alone and is reported with its
    # line number while the good rows around it are kept.
    class Runner
      BATCH_SIZE = 500

      # The message for a row whose external_id an earlier row in the file used.
      def self.duplicate_message(row, mapping, seen)
        header = mapping.external_id_header
        id = header && row[header].presence
        return nil unless id
        return "external_id #{id} is already used on line #{seen[id]} of this file" if seen.key?(id)

        seen[id] = row.line
        nil
      end

      def initialize(file, mapping, user: nil, move_deals: true)
        @file = file
        @mapping = mapping
        @builder = RowBuilder.new(mapping, user: user, move_deals: move_deals)
      end

      def call
        report = Report.new
        seen = {}
        @file.rows.each_slice(BATCH_SIZE) do |batch|
          saved = []
          Rapport::Search.deferring do
            ActiveRecord::Base.transaction do
              @builder.preload(batch)
              batch.each { |row| write(row, seen, report, saved) }
            end
          end
          Rapport::Search.index_all(saved)
        end
        report
      end

      private
        def write(row, seen, report, saved)
          if (duplicate = self.class.duplicate_message(row, @mapping, seen))
            return report.add(row.line, :error, [ duplicate ])
          end

          built = @builder.build(row)
          return report.add(row.line, :error, built.messages) if built.messages.any?

          record = built.record
          if record.persisted? && record.valid? && @builder.unchanged?(built)
            return report.add(row.line, :unchanged)
          end

          new_company = record.respond_to?(:company) && record.company&.new_record?
          ActiveRecord::Base.transaction(requires_new: true) do
            record.save!
            built.outcome&.apply(record, by: @builder.user || record.try(:owner))
          end
          saved << record
          saved << record.company if new_company
          report.add(row.line, built.action)
        rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique, ActiveRecord::InvalidForeignKey => e
          @builder.reset_cache
          messages = e.respond_to?(:record) && e.record ? e.record.errors.full_messages : [ e.message.lines.first.strip ]
          report.add(row.line, :error, messages.presence || [ "could not be saved" ])
        end
    end
  end
end
