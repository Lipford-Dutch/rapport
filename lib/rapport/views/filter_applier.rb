module Rapport
  module Views
    # Applies individual validated filter hashes to an ActiveRecord relation.
    class FilterApplier
      def initialize(model, record_type, user: nil, notes: [])
        @model = model
        @record_type = record_type.to_s
        @user = user
        @notes = notes
      end

      def apply(scope, filter)
        return scope unless filter.is_a?(Hash)

        field = filter["field"].to_s
        op = filter["op"].to_s
        value = filter["value"]
        return scope unless SavedView::OPS.include?(op)
        return apply_token(scope, field, op, value) if Tokens.me?(value) || Tokens.today?(value) || Tokens.malformed_today?(value)
        problem = value_problem(field, op, value)
        return refuse(scope, filter, problem) if problem

        if field == "tag"
          apply_tag(scope, op, value)
        elsif (key = Query.extract_custom_key(field))
          apply_custom(scope, key, op, value)
        elsif (meta = Query::CORE_FILTER_FIELDS.dig(@record_type, field))
          apply_core(scope, field, meta, op, value)
        else
          scope
        end
      end

      private
        # A value its field cannot compare with matches nothing, and says so.
        def refuse(scope, filter, problem)
          note = "#{Query.filter_phrase(@record_type, filter)}: #{problem}, so this filter matches nothing"
          @notes << note unless @notes.include?(note)
          scope.none
        end

        def value_problem(field, op, value)
          if (key = Query.extract_custom_key(field))
            custom = @model.active_custom_field(key)
            FilterValues.custom_problem(@model, custom, op, value) if custom && !custom.multi_select?
          else
            FilterValues.problem(Query::CORE_FILTER_FIELDS.dig(@record_type, field, :type), op, value)
          end
        end

        # @me and @today (with an optional day offset); a token used where it
        # cannot work matches nothing.
        def apply_token(scope, field, op, value)
          return scope.none if Tokens.error(@record_type, field, op, value)

          if Tokens.me?(value)
            return scope.none.tap { @notes << Tokens::NO_USER_NOTE unless @notes.include?(Tokens::NO_USER_NOTE) } unless @user

            # "is not me" keeps a record with no owner (contacts and companies may have none).
            owner = @model.arel_table[:owner_id]
            op == "eq" ? scope.where(owner.eq(@user.id)) : scope.where(owner.eq(nil).or(owner.not_eq(@user.id)))
          elsif (key = Query.extract_custom_key(field))
            apply_custom(scope, key, op, Tokens.date(value).iso8601)
          elsif Query::CORE_FILTER_FIELDS.dig(@record_type, field, :type) == :date
            apply_arel_op(scope, @model.arel_table[field], op, Tokens.date(value), :date)
          else
            apply_day(scope, @model.arel_table[field], op, Tokens.date(value))
          end
        end

        # A whole day in the app's zone: lt is before it starts, gt after it ends.
        def apply_day(scope, attr, op, day)
          case op
          when "eq" then scope.where(attr.between(day.beginning_of_day..day.end_of_day))
          when "lt" then scope.where(attr.lt(day.beginning_of_day))
          else scope.where(attr.gt(day.end_of_day))
          end
        end

        def apply_tag(scope, op, value)
          norm = Tag.normalize_name(value)
          case op
          when "eq"
            return scope.none if norm.blank?
            scope.tagged_with(norm)
          when "not_eq"
            return scope if norm.blank?
            tagged_ids = Tagging.joins(:tag)
              .where(taggable_type: @record_type, tags: { name: norm })
              .select(:taggable_id)
            scope.where.not(id: tagged_ids)
          when "contains"
            return scope.none if norm.blank?
            pattern = "%#{ActiveRecord::Base.sanitize_sql_like(norm)}%"
            tagged_ids = Tagging.joins(:tag)
              .where(taggable_type: @record_type)
              .where("LOWER(tags.name) LIKE ? ESCAPE '\\'", pattern)
              .select(:taggable_id)
            scope.where(id: tagged_ids)
          when "gt"
            return scope.none if norm.blank?
            tagged_ids = Tagging.joins(:tag)
              .where(taggable_type: @record_type)
              .where("tags.name > ?", norm)
              .select(:taggable_id)
            scope.where(id: tagged_ids)
          when "lt"
            return scope.none if norm.blank?
            tagged_ids = Tagging.joins(:tag)
              .where(taggable_type: @record_type)
              .where("tags.name < ?", norm)
              .select(:taggable_id)
            scope.where(id: tagged_ids)
          when "is_empty"
            tagged_ids = Tagging.where(taggable_type: @record_type).select(:taggable_id)
            scope.where.not(id: tagged_ids)
          when "is_present"
            tagged_ids = Tagging.where(taggable_type: @record_type).select(:taggable_id)
            scope.where(id: tagged_ids)
          else
            scope
          end
        end

        def apply_custom(scope, key, op, value)
          field = @model.active_custom_field(key)
          return scope.none unless field

          return apply_choices(scope, field, op, value) if field.multi_select?

          table = @model.quoted_table_name
          path = "$.#{field.key}"
          extract = "json_extract(#{table}.custom_values, ?)"

          case op
          when "eq"
            scope.where_custom(field.key, value)
          when "not_eq"
            norm = @model.normalize_custom_query_value(field, value)
            scope.where("#{extract} IS NULL OR #{extract} != ?", path, path, norm)
          when "contains"
            pattern = "%#{ActiveRecord::Base.sanitize_sql_like(value.to_s.downcase)}%"
            scope.where("LOWER(CAST(#{extract} AS TEXT)) LIKE ? ESCAPE '\\'", path, pattern)
          when "gt"
            norm = @model.normalize_custom_query_value(field, value)
            scope.where("#{extract} > ?", path, norm)
          when "lt"
            norm = @model.normalize_custom_query_value(field, value)
            scope.where("#{extract} < ?", path, norm)
          when "is_empty"
            scope.where("#{extract} IS NULL OR #{extract} = ''", path, path)
          when "is_present"
            scope.where("#{extract} IS NOT NULL AND #{extract} != ''", path, path)
          else
            scope
          end
        end

        # A multi-select holds a list: is and is not ask whether one of its
        # choices is the value, contains whether one holds the text.
        def apply_choices(scope, field, op, value)
          path = "$.#{field.key}"
          chosen = "SELECT 1 FROM json_each(#{@model.quoted_table_name}.custom_values, ?) AS chosen"
          case op
          when "eq"
            scope.where_custom(field.key, value)
          when "not_eq"
            scope.where("NOT EXISTS (#{chosen} WHERE LOWER(chosen.value) = ?)", path, value.to_s.strip.downcase)
          when "contains"
            pattern = "%#{ActiveRecord::Base.sanitize_sql_like(value.to_s.downcase)}%"
            scope.where("EXISTS (#{chosen} WHERE LOWER(chosen.value) LIKE ? ESCAPE '\\')", path, pattern)
          when "is_empty"
            scope.where("NOT EXISTS (#{chosen} WHERE chosen.value != '')", path)
          when "is_present"
            scope.where("EXISTS (#{chosen} WHERE chosen.value != '')", path)
          else
            scope.none
          end
        end

        def apply_core(scope, field, meta, op, value)
          case meta[:type]
          when :association
            apply_association(scope, meta[:assoc], meta[:column], op, value)
          when :contact_name
            apply_contact_name(scope, op, value)
          when :date
            apply_date(scope, @model.arel_table[field], op, value)
          when :datetime
            apply_datetime(scope, @model.arel_table[field], op, value)
          else
            attr = @model.arel_table[field]
            coerced = coerce_core_value(meta[:type], value)
            apply_arel_op(scope, attr, op, coerced, meta[:type])
          end
        end

        # A calendar day compared with one (#apply has refused a value that is no date).
        def apply_date(scope, attr, op, value)
          return apply_arel_op(scope, attr, op, value, :date) unless FilterValues::COMPARING_OPS.include?(op)

          apply_arel_op(scope, attr, op, FilterValues.date(value), :date)
        end

        # A calendar day given for a moment ("Closed is after 2026-10-31") means
        # the whole day in the app's zone; any other value compares as before.
        def apply_datetime(scope, attr, op, value)
          day = FilterValues.date(value) if %w[eq lt gt].include?(op)
          return apply_day(scope, attr, op, day) if day

          apply_arel_op(scope, attr, op, value.to_s, :datetime)
        end

        def apply_association(scope, assoc, column, op, value)
          reflection = @model.reflect_on_association(assoc)
          assoc_table = reflection.klass.arel_table
          joined = scope.left_outer_joins(assoc)
          apply_arel_op(joined, assoc_table[column], op, value.to_s, :text)
        end

        def apply_contact_name(scope, op, value)
          # No contact reads as an empty name, so "is empty" and "is not" keep it.
          joined = scope.left_outer_joins(:contact)
          expr = "TRIM(COALESCE(contacts.first_name, '') || ' ' || COALESCE(contacts.last_name, ''))"
          case op
          when "eq"
            joined.where("LOWER(#{expr}) = ?", value.to_s.downcase)
          when "not_eq"
            joined.where("LOWER(#{expr}) != ?", value.to_s.downcase)
          when "contains"
            pattern = "%#{ActiveRecord::Base.sanitize_sql_like(value.to_s.downcase)}%"
            joined.where("LOWER(#{expr}) LIKE ? ESCAPE '\\'", pattern)
          when "gt"
            joined.where("#{expr} > ?", value.to_s)
          when "lt"
            joined.where("#{expr} < ?", value.to_s)
          when "is_empty"
            joined.where("#{expr} = ''")
          when "is_present"
            joined.where("#{expr} != ''")
          else
            joined
          end
        end

        def apply_arel_op(scope, attr, op, value, type)
          case op
          when "eq"
            if type == :text
              scope.where(attr.lower.eq(value.to_s.downcase))
            else
              scope.where(attr.eq(value))
            end
          when "not_eq"
            if type == :text
              scope.where(attr.eq(nil).or(attr.lower.not_eq(value.to_s.downcase)))
            else
              scope.where(attr.eq(nil).or(attr.not_eq(value)))
            end
          when "contains"
            pattern = "%#{ActiveRecord::Base.sanitize_sql_like(value.to_s.downcase)}%"
            scope.where(attr.lower.matches(pattern, "\\"))
          when "gt"
            scope.where(attr.gt(value))
          when "lt"
            scope.where(attr.lt(value))
          when "is_empty"
            if type == :text
              scope.where(attr.eq(nil).or(attr.eq(Arel::Nodes::Quoted.new(""))))
            else
              scope.where(attr.eq(nil))
            end
          when "is_present"
            if type == :text
              scope.where(attr.not_eq(nil).and(attr.not_eq(Arel::Nodes::Quoted.new(""))))
            else
              scope.where(attr.not_eq(nil))
            end
          else
            scope
          end
        end

        def coerce_core_value(type, value)
          return nil if value.nil?

          type == :number ? FilterValues.number(value) || value.to_s : value.to_s
        end
    end
  end
end
