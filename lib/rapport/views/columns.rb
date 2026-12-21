module Rapport
  module Views
    # Column resolution and ordering for Contacts, Companies and Deals lists
    # and saved views. Name always stays first.
    module Columns
      Choice = Data.define(:key, :label, :checked, :locked, :custom)

      module_function

      def default_for(record_type, view: nil)
        case record_type.to_s
        when "Contact"
          %w[name company title email phone tags]
        when "Company"
          %w[name website phone owner tags]
        when "Deal"
          case view.to_s
          when "won", "lost"
            %w[name contact stage value owner tags closed_at]
          when "archived"
            %w[name contact stage value owner tags]
          else
            %w[name contact stage value owner expected_close_on tags]
          end
        else
          %w[name]
        end
      end

      def core_for(record_type)
        Array(Query::CORE_COLUMNS[record_type.to_s])
      end

      def normalize(record_type, raw_cols, custom_fields: nil)
        core = core_for(record_type)
        active_custom = (custom_fields || CustomField.active_for(record_type)).map(&:key)

        Array(raw_cols).flat_map { |c| c.to_s.split(",") }.filter_map do |raw|
          token = raw.strip
          next if token.blank?

          if core.include?(token)
            token
          elsif (key = Query.extract_custom_key(token))
            "custom.#{key}" if active_custom.include?(key)
          elsif active_custom.include?(token)
            "custom.#{token}"
          end
        end.uniq
      end

      def resolve(record_type, params_cols: nil, has_cols_param: false, saved_view: nil, view: nil, sort: nil, custom_fields: nil)
        defaults = default_for(record_type, view: view)
        core = core_for(record_type)

        cols =
          if has_cols_param
            raw = Array(params_cols).flat_map { |c| c.to_s.split(",") }.map(&:strip).reject(&:blank?).uniq
            if raw.empty?
              defaults.dup
            elsif legacy_custom_only?(raw, core)
              defaults + normalize(record_type, raw, custom_fields: custom_fields)
            else
              normalize(record_type, raw, custom_fields: custom_fields)
            end
          elsif saved_view&.column_list&.any?
            normalize(record_type, saved_view.column_list, custom_fields: custom_fields)
          else
            defaults.dup
          end

        cols = [ "name" ] + (cols - [ "name" ])

        if !has_cols_param && sort.present?
          sort_col = sort.to_s.sub(/\Acustom:/, "custom.")
          if valid_column_for?(record_type, sort_col, custom_fields: custom_fields) && !cols.include?(sort_col)
            cols << sort_col
          end
        end

        cols.uniq
      end

      def ordered_choices(record_type, visible_columns, custom_fields: nil)
        fields = custom_fields || CustomField.active_for(record_type)
        core = core_for(record_type)
        custom_keys = fields.map { |f| "custom.#{f.key}" }
        shown = [ "name" ] + (Array(visible_columns) - [ "name" ])
        shown &= (core + custom_keys)
        rest = (core - shown) + (custom_keys - shown)

        (shown + rest).map do |key|
          Choice.new(
            key: key,
            label: label_for(record_type, key, custom_fields: fields),
            checked: shown.include?(key),
            locked: key == "name",
            custom: key.start_with?("custom.")
          )
        end
      end

      def label_for(record_type, col, custom_fields: nil)
        name = col.to_s
        return "Name" if name == "name"
        return "Tags" if name == "tags"

        if (key = Query.extract_custom_key(name))
          cf = custom_fields&.find { |f| f.key == key } || CustomField.find_cached(record_type.to_s, key)
          return cf ? cf.label : key.humanize
        end

        Query.field_label(record_type, name)
      end

      def custom_fields_in(columns, available_custom_fields)
        by_key = available_custom_fields.index_by(&:key)
        Array(columns).filter_map do |col|
          key = Query.extract_custom_key(col)
          by_key[key] if key
        end
      end

      def legacy_custom_only?(raw, core)
        raw.none? { |c| core.include?(c) || c.start_with?("custom.", "custom:") }
      end

      def valid_column_for?(record_type, col, custom_fields: nil)
        return true if core_for(record_type).include?(col)

        key = Query.extract_custom_key(col)
        return false unless key

        (custom_fields || CustomField.active_for(record_type)).any? { |f| f.key == key }
      end
    end
  end
end
