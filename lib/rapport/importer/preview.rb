module Rapport
  module Importer
    # A dry run: for every row, whether it would create, update or fail (with
    # its line number and why). Nothing is written.
    class Preview
      def initialize(file, mapping, user: nil)
        @file = file
        @mapping = mapping
        @builder = RowBuilder.new(mapping, user: user)
      end

      def call
        report = Report.new
        seen = {}
        @file.rows.each_slice(Runner::BATCH_SIZE) do |batch|
          @builder.preload(batch)
          batch.each { |row| check(row, seen, report) }
        end
        report
      end

      private
        def check(row, seen, report)
          if (duplicate = Runner.duplicate_message(row, @mapping, seen))
            return report.add(row.line, :error, [ duplicate ])
          end

          built = @builder.build(row)
          messages = built.messages
          messages += built.record.errors.full_messages unless built.record.valid?
          if messages.any?
            report.add(row.line, :error, messages.uniq)
          else
            action = @builder.unchanged?(built) ? :unchanged : built.action
            report.add(row.line, action)
          end
        end
    end
  end
end
