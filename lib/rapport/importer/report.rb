module Rapport
  module Importer
    # What an import did, or a preview would do, row by row.
    class Report
      RowResult = Data.define(:line, :action, :messages)

      attr_reader :results

      def initialize
        @results = []
      end

      def add(line, action, messages = [])
        @results << RowResult.new(line: line, action: action, messages: messages)
      end

      def count(action)
        @results.count { |r| r.action == action }
      end

      def created = count(:create)
      def updated = count(:update)
      def unchanged = count(:unchanged)
      def failed = count(:error)

      def errors
        @results.select { |r| r.action == :error }
      end

      def ok?
        failed.zero?
      end

      def error_lines
        errors.map { |r| "line #{r.line}: #{r.messages.join('; ')}" }
      end
    end
  end
end
