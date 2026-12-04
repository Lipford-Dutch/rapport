require "csv"

module Rapport
  module Importer
    # Records as CSV, in the scope's order, a batch at a time so a large list
    # streams. Headers are the import field names, so a file exported here maps
    # itself on import. Cells that a spreadsheet would run as a formula (they
    # start with = + - @, a tab or a carriage return) are prefixed with '.
    class Export
      BATCH_SIZE = 500
      FORMULA_START = /\A[=+\-@\t\r]/

      COLUMNS = {
        "Contact" => {
          "id" => :id, "external_id" => :external_id, "first_name" => :first_name, "last_name" => :last_name,
          "email" => :email, "phone" => :phone, "title" => :title, "notes" => :notes,
          "company" => ->(r) { r.company&.name }, "company_external_id" => ->(r) { r.company&.external_id },
          "tags" => ->(r) { r.tag_list.presence }, "archived_at" => ->(r) { r.archived_at&.utc&.iso8601 }
        },
        "Company" => {
          "id" => :id, "external_id" => :external_id, "name" => :name, "website" => :website, "phone" => :phone,
          "address" => :address, "notes" => :notes, "tags" => ->(r) { r.tag_list.presence },
          "archived_at" => ->(r) { r.archived_at&.utc&.iso8601 }
        },
        "Deal" => {
          "id" => :id, "external_id" => :external_id, "name" => :name, "value" => ->(r) { format("%.2f", r.value) },
          "stage" => ->(r) { r.stage.key }, "status" => :status,
          "contact_external_id" => ->(r) { r.contact.external_id }, "contact_email" => ->(r) { r.contact.email },
          "company" => ->(r) { r.company&.name }, "company_external_id" => ->(r) { r.company&.external_id },
          "owner_email" => ->(r) { r.owner.email_address }, "tags" => ->(r) { r.tag_list.presence },
          "closed_at" => ->(r) { r.closed_at&.utc&.iso8601 }, "archived_at" => ->(r) { r.archived_at&.utc&.iso8601 }
        },
        "Task" => {
          "id" => :id, "title" => :title, "due_on" => ->(r) { r.due_on.iso8601 },
          "owner_email" => ->(r) { r.owner.email_address }, "subject_type" => :subject_type, "subject_id" => :subject_id,
          "completed_at" => ->(r) { r.completed_at&.utc&.iso8601 }
        }
      }.freeze

      def self.escape(value)
        value.is_a?(String) && FORMULA_START.match?(value) ? "'#{value}" : value
      end

      # custom_fields: the custom columns to add, in order (none for tasks).
      def initialize(record_type, scope, custom_fields: [])
        @columns = COLUMNS.fetch(record_type)
        @scope = scope
        @custom_fields = custom_fields
      end

      def headers
        @columns.keys + @custom_fields.map { |f| "custom.#{f.key}" }
      end

      # An enumerator of CSV lines, the header line first.
      def lines
        Enumerator.new do |out|
          out << CSV.generate_line(headers)
          each_record { |record| out << CSV.generate_line(row(record).map { |v| self.class.escape(v) }) }
        end
      end

      def to_csv
        lines.to_a.join
      end

      def row(record)
        core = @columns.values.map { |reader| reader.is_a?(Proc) ? reader.call(record) : record.public_send(reader) }
        core + @custom_fields.map { |f| record.raw_custom_value(f.key) }
      end

      private
        # Offset batches keep the scope's own order, which find_each would replace.
        def each_record(&block)
          offset = 0
          loop do
            batch = @scope.limit(BATCH_SIZE).offset(offset).to_a
            batch.each(&block)
            break if batch.size < BATCH_SIZE

            offset += BATCH_SIZE
          end
        end
    end
  end
end
