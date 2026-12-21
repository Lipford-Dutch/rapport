module Rapport
  module Views
    # Turns a SavedView (or ad-hoc filter/sort params) into an ActiveRecord relation
    # using strict per-record-type allow-lists and parameterized SQL.
    class Query
      CORE_FILTER_FIELDS = {
        "Contact" => {
          "first_name" => { type: :text, label: "First name" },
          "last_name" => { type: :text, label: "Last name" },
          "email" => { type: :text, label: "Email" },
          "phone" => { type: :text, label: "Phone" },
          "title" => { type: :text, label: "Title" },
          "company" => { type: :association, assoc: :company, column: :name, label: "Company" },
          "owner" => { type: :association, assoc: :owner, column: :name, label: "Owner" },
          "created_at" => { type: :datetime, label: "Created" },
          "updated_at" => { type: :datetime, label: "Updated" },
          "last_activity_at" => { type: :datetime, label: "Last activity" }
        },
        "Company" => {
          "name" => { type: :text, label: "Name" },
          "website" => { type: :text, label: "Website" },
          "phone" => { type: :text, label: "Phone" },
          "address" => { type: :text, label: "Address" },
          "owner" => { type: :association, assoc: :owner, column: :name, label: "Owner" },
          "created_at" => { type: :datetime, label: "Created" },
          "updated_at" => { type: :datetime, label: "Updated" },
          "last_activity_at" => { type: :datetime, label: "Last activity" }
        },
        "Deal" => {
          "name" => { type: :text, label: "Name" },
          "status" => { type: :text, label: "Status" },
          "stage" => { type: :association, assoc: :stage, column: :key, label: "Stage" },
          "value" => { type: :number, label: "Value" },
          "owner" => { type: :association, assoc: :owner, column: :name, label: "Owner" },
          # One member exactly, where two share a name (the Reports page links by it).
          "owner_email" => { type: :association, assoc: :owner, column: :email_address, label: "Owner email" },
          "pipeline" => { type: :association, assoc: :pipeline, column: :key, label: "Pipeline" },
          "lost_reason" => { type: :text, label: "Lost reason" },
          "expected_close_on" => { type: :date, label: "Expected close" },
          "contact" => { type: :contact_name, label: "Contact" },
          "company" => { type: :association, assoc: :company, column: :name, label: "Company" },
          "closed_at" => { type: :datetime, label: "Closed" },
          "created_at" => { type: :datetime, label: "Created" },
          "updated_at" => { type: :datetime, label: "Updated" },
          "last_activity_at" => { type: :datetime, label: "Last activity" }
        }
      }.freeze

      CORE_SORT_FIELDS = {
        "Contact" => Contact::SORT_COLUMNS,
        "Company" => Company::SORT_COLUMNS,
        "Deal" => Deal::SORT_COLUMNS
      }.freeze

      CORE_COLUMNS = {
        "Contact" => %w[name company title email phone owner tags updated_at last_activity_at],
        "Company" => %w[name website phone address owner tags updated_at last_activity_at],
        "Deal" => %w[name contact stage value owner tags status lost_reason expected_close_on closed_at updated_at last_activity_at]
      }.freeze

      # Core columns a list shows only when a view asks for them (or it is
      # sorted by one); the rest of CORE_COLUMNS are the default columns.
      OPTIONAL_COLUMNS = {
        "Contact" => %w[owner updated_at last_activity_at],
        "Company" => %w[address updated_at last_activity_at],
        "Deal" => %w[status lost_reason expected_close_on closed_at updated_at last_activity_at]
      }.freeze

      OP_LABELS = {
        "eq" => "is",
        "not_eq" => "is not",
        "contains" => "contains",
        "gt" => "is greater than",
        "lt" => "is less than",
        "is_empty" => "is empty",
        "is_present" => "is present"
      }.freeze

      # How a comparison reads against a day: "Last activity is before 3 days ago".
      DATE_OP_LABELS = {
        "eq" => "is",
        "lt" => "is before",
        "gt" => "is after"
      }.freeze

      def self.model_for(record_type)
        case record_type.to_s
        when "Contact" then Contact
        when "Company" then Company
        when "Deal" then Deal
        else raise ArgumentError, "Unknown record_type: #{record_type}"
        end
      end

      def self.valid_filter_field?(record_type, field, extra_custom_keys: [])
        name = field.to_s
        return true if name == "tag"
        return true if CORE_FILTER_FIELDS.dig(record_type.to_s, name)

        valid_custom_field_ref?(record_type, name, extra_custom_keys: extra_custom_keys)
      end

      def self.valid_sort_field?(record_type, field, extra_custom_keys: [])
        name = field.to_s
        return true if Array(CORE_SORT_FIELDS[record_type.to_s]).include?(name)

        valid_custom_field_ref?(record_type, name, extra_custom_keys: extra_custom_keys)
      end

      def self.valid_column?(record_type, col, extra_custom_keys: [])
        name = col.to_s
        return true if Array(CORE_COLUMNS[record_type.to_s]).include?(name)

        valid_custom_field_ref?(record_type, name, extra_custom_keys: extra_custom_keys)
      end

      def self.valid_custom_field_ref?(record_type, ref, extra_custom_keys: [])
        key = extract_custom_key(ref)
        return false unless key && CustomField::KEY_FORMAT.match?(key)
        return true if extra_custom_keys.include?(key)

        CustomField.active_for(record_type).any? { |f| f.key == key }
      end

      def self.extract_custom_key(ref)
        str = ref.to_s
        return str.delete_prefix("custom.") if str.start_with?("custom.")
        return str.delete_prefix("custom:") if str.start_with?("custom:")

        nil
      end

      def self.filter_fields_for(record_type)
        core = CORE_FILTER_FIELDS.fetch(record_type.to_s, {}).map { |k, meta| [ meta[:label], k ] }
        core << [ "Tag", "tag" ]
        custom = CustomField.active_for(record_type).map { |f| [ f.label, "custom.#{f.key}" ] }
        core + custom
      end

      def self.field_label(record_type, field)
        name = field.to_s
        return "Tag" if name == "tag"
        if (meta = CORE_FILTER_FIELDS.dig(record_type.to_s, name))
          return meta[:label]
        end
        if (key = extract_custom_key(name))
          cf = CustomField.find_cached(record_type, key)
          return cf ? cf.label : key.humanize
        end
        name.humanize
      end

      def self.filter_phrase(record_type, filter, pipeline: nil)
        field = filter["field"]
        op = filter["op"]
        value = filter["value"]
        field_name = field_label(record_type, field)
        op_label = OP_LABELS[op] || op
        return "#{field_name} #{op_label}" if SavedView::VALUELESS_OPS.include?(op)
        return "#{field_name} #{op_label} me" if Tokens.me?(value)

        if Tokens.today?(value)
          return "#{field_name} #{DATE_OP_LABELS.fetch(op, op_label)} #{Tokens.phrase(value)}"
        end

        kind = FieldTypes.kind_for(record_type, field)
        if kind.in?(%i[date datetime]) && (parsed_date = FilterValues.date(value.to_s.first(10))) && (kind == :date || FilterValues.datetime?(value))
          "#{field_name} #{DATE_OP_LABELS.fetch(op, op_label)} #{parsed_date.strftime('%b %-d, %Y')}"
        else
          "#{field_name} #{op_label} #{format_filter_value(kind, value, pipeline: pipeline)}"
        end
      end

      def self.format_filter_value(kind, value, pipeline: nil)
        str = value.to_s.strip
        case kind
        when :checkbox
          word = str.downcase
          return "Yes" if HasCustomFields::TRUE_WORDS.include?(word)
          return "No" if HasCustomFields::FALSE_WORDS.include?(word)
          str
        when :stage
          scope = pipeline ? pipeline.stages : Stage.all
          scope.where("LOWER(key) = ?", str.downcase).pick(:name) || str
        when :pipeline
          Pipeline.where("LOWER(key) = ?", str.downcase).pick(:name) || str
        else
          value
        end
      end

      # Notes for the reader, such as "@me matches nothing", filled by #relation.
      attr_reader :notes

      # user: who @me means; the signed-in member unless given.
      def initialize(record_type:, base_scope: nil, filters: [], sort: nil, user: Current.user)
        @record_type = record_type.to_s
        @model = self.class.model_for(@record_type)
        @base_scope = base_scope || @model.active
        @filters = Array(filters)
        @sort = sort
        @user = user
        @notes = []
      end

      def self.from_view(view, base_scope: nil, user: Current.user)
        new(
          record_type: view.record_type,
          base_scope: base_scope,
          filters: view.filter_list,
          sort: view.sort,
          user: user
        )
      end

      def relation
        scope = @base_scope
        applier = FilterApplier.new(@model, @record_type, user: @user, notes: @notes)
        @filters.each do |filter|
          scope = applier.apply(scope, filter)
        end
        apply_sort(scope)
      end

      private
        def apply_sort(scope)
          return scope unless @sort.is_a?(Hash) && @sort["field"].present?

          field = @sort["field"].to_s
          dir = @sort["direction"].to_s == "desc" ? "desc" : "asc"
          if (key = self.class.extract_custom_key(field))
            scope.order_by_custom(key, dir)
          else
            scope.sorted_by(field, dir)
          end
        end
    end
  end
end
