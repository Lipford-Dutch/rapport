module Rapport
  module Importer
    # A dry run: for every row, whether it would create, update or fail (with
    # its line number and why). Nothing is written.
    class Preview
      def initialize(file, mapping, user: nil)
        @file = file
        @builder = RowBuilder.new(mapping, rows: file.rows, user: user)
      end

      def call
        report = Report.new
        @file.rows.each_slice(Runner::BATCH_SIZE) do |batch|
          @builder.preload(batch)
          batch.each { |row| check(row, report) }
        end
        report
      end

      private
        def check(row, report)
          built = @builder.build(row)
          return report.add(row.line, :error, built.messages) if built.record.nil?

          messages = built.messages
          messages += built.record.errors.full_messages unless built.record.valid?
          if messages.any?
            report.add(row.line, :error, messages.uniq)
          else
            action = @builder.unchanged?(built) ? :unchanged : built.action
            report.add(row.line, action, matched_by: built.matched_by)
          end
        end
    end
  end
end
