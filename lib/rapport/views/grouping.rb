module Rapport
  module Views
    # A saved view's optional group_by: one core field or custom field whose
    # value splits the list into sections, each with a count (and, for deals,
    # a value total) taken over the whole list, not just the page shown.
    class Grouping
      Group = Data.define(:key, :count, :total, :records)

      # Core fields a list can be grouped by. An association groups by its
      # foreign key and orders by the associated row; a column by its value.
      CORE_FIELDS = {
        "Contact" => {
          "company" => { fk: :company_id, order_by: [ "Company", :name ] },
          "title" => { column: :title },
          "owner" => { fk: :owner_id, order_by: [ "User", :name ] }
        },
        "Company" => {
          "owner" => { fk: :owner_id, order_by: [ "User", :name ] }
        },
        "Deal" => {
          "stage" => { fk: :stage_id, order_by: [ "Stage", :position ] },
          "owner" => { fk: :owner_id, order_by: [ "User", :name ] },
          "status" => { column: :status },
          "company" => { fk: :company_id, order_by: [ "Company", :name ] },
          "lost_reason" => { column: :lost_reason },
          "expected_close_on" => { column: :expected_close_on }
        }
      }.freeze

      def self.valid?(record_type, field, extra_custom_keys: [])
        name = field.to_s
        return true if CORE_FIELDS.fetch(record_type.to_s, {}).key?(name)

        Query.valid_custom_field_ref?(record_type, name, extra_custom_keys: extra_custom_keys)
      end

      # [label, value] pairs for a select.
      def self.options_for(record_type)
        core = CORE_FIELDS.fetch(record_type.to_s, {}).keys.map { |k| [ Query.field_label(record_type, k), k ] }
        custom = CustomField.active_for(record_type).map { |f| [ f.label, "custom.#{f.key}" ] }
        core + custom
      end

      # A grouping for the view, or nil when it has none or names a field that
      # no longer exists (a retired custom field).
      def self.for(record_type, field)
        return nil if field.blank?

        name = field.to_s
        if (key = Query.extract_custom_key(name))
          cf = CustomField.find_cached(record_type.to_s, key)
          return nil unless cf && cf.retired_at.nil?
        else
          return nil unless CORE_FIELDS.fetch(record_type.to_s, {}).key?(name)
        end
        new(record_type, name)
      end

      attr_reader :record_type, :field

      def initialize(record_type, field)
        @record_type = record_type.to_s
        @field = field.to_s
        @model = Query.model_for(@record_type)
        @table = @model.table_name
      end

      def label
        Query.field_label(@record_type, @field)
      end

      def custom_field
        key = Query.extract_custom_key(@field)
        key && CustomField.find_cached(@record_type, key)
      end

      def core_meta
        CORE_FIELDS.dig(@record_type, @field)
      end

      def association
        core_meta&.dig(:fk) ? @field.to_sym : nil
      end

      # The list ordered by group first (empty values last), then by its own sort.
      def order(scope)
        empty = Arel::Nodes::Grouping.new(key_node.eq(nil).or(key_node.eq(Arel::Nodes.build_quoted(""))))
        empty_last = Arel::Nodes::Case.new.when(empty).then(1).else(0)
        scope.reorder(empty_last.asc, order_node.asc, *scope.order_values)
      end

      # Groups for the page's records, in order, with counts and totals over
      # the whole scope.
      def groups(scope, records)
        records = records.to_a
        return [] if records.empty?

        bare = scope.unscope(:order, :limit, :offset).except(:includes, :preload, :eager_load)
        keys = bare.where(id: records.map(&:id)).pluck(@model.arel_table[:id], key_node)
          .to_h { |id, key| [ id, normalize(key) ] }
        counts = merge_blank(bare.group(key_node).count)
        totals = @record_type == "Deal" ? merge_blank(bare.group(key_node).sum(:value)) : {}

        records.chunk_while { |a, b| keys[a.id] == keys[b.id] }.map do |chunk|
          key = keys[chunk.first.id]
          Group.new(key: key, count: counts.fetch(key, chunk.size), total: totals[key], records: chunk)
        end
      end

      private
        # The value rows are grouped by: a column, a foreign key, or a custom
        # field's value in the JSON column.
        def key_node
          @key_node ||=
            if (key = Query.extract_custom_key(@field))
              Arel::Nodes::NamedFunction.new("json_extract", [
                @model.arel_table[:custom_values], Arel::Nodes.build_quoted("$.#{key}")
              ])
            else
              @model.arel_table[core_meta[:fk] || core_meta[:column]]
            end
        end

        # What groups are ordered by: the associated row's name or position
        # for a foreign key, else the value itself.
        def order_node
          class_name, column = core_meta&.dig(:order_by)
          return key_node unless class_name

          table = class_name.constantize.arel_table
          Arel::Nodes::Grouping.new(table.project(table[column]).where(table[:id].eq(key_node)).ast)
        end

        def normalize(key)
          key.respond_to?(:empty?) && key.empty? ? nil : key
        end

        def merge_blank(hash)
          hash.each_with_object(Hash.new(0)) { |(k, v), acc| acc[normalize(k)] += v }
        end
    end
  end
end
