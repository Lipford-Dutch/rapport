module Rapport
  module Importer
    # What an import did, or a preview would do, row by row.
    class Report
      # matched_by: what found the existing record (external_id, email, website or
      # name), nil for a row that creates one.
      RowResult = Data.define(:line, :action, :messages, :matched_by)

      attr_reader :results

      def initialize
        @results = []
      end

      def add(line, action, messages = [], matched_by: nil)
        @results << RowResult.new(line: line, action: action, messages: messages, matched_by: matched_by)
      end

      def count(action)
        @results.count { |r| r.action == action }
      end

      def created = count(:create)
      def updated = count(:update)
      def unchanged = count(:unchanged)
      def failed = count(:error)

      # How many rows were matched by what, such as {"email" => 12}.
      def matches
        @results.filter_map(&:matched_by).tally
      end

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
