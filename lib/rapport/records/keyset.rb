require "base64"
require "bigdecimal"
require "json"

module Rapport
  module Records
    # Keyset cursor encoding, decoding, and SQL WHERE clause generation for
    # stable API pagination across default id order, saved-view sorts, and
    # reverse-chronological timelines. Legacy v1 offset cursors remain accepted.
    module Keyset
      Spec = Data.define(:sql, :dir, :nulls, :type, :extract)

      TIMELINE_SPECS = [
        Spec.new(
          sql: '"activities"."occurred_at"',
          dir: :desc,
          nulls: :last,
          type: :datetime,
          extract: ->(r) { r.occurred_at }
        )
      ].freeze

      module_function

      def encode(payload)
        Base64.urlsafe_encode64(JSON.generate(payload), padding: false)
      end

      def decode(raw)
        decoded = Base64.urlsafe_decode64(raw.to_s)
        data = JSON.parse(decoded)
        raise ValidationError.new("Invalid pagination cursor") unless data.is_a?(Hash)

        if data.key?("offset")
          offset = data["offset"]
          raise ValidationError.new("Invalid pagination cursor") unless offset.is_a?(Integer) && offset >= 0

          return { "offset" => offset }
        end

        if data["v"] == 2 && data["id"].is_a?(Integer) && data["id"].positive?
          vals = data["vals"]
          if !vals.nil? && !vals.is_a?(Array)
            raise ValidationError.new("Invalid pagination cursor")
          end
          return { "v" => 2, "id" => data["id"], "vals" => vals || [] }
        end

        raise ValidationError.new("Invalid pagination cursor")
      rescue ArgumentError, JSON::ParserError
        raise ValidationError.new("Invalid pagination cursor")
      end

      def cursor_for(record, specs: [])
        payload = { "v" => 2, "id" => record.id }
        if specs.any?
          payload["vals"] = specs.map { |spec| serialize_value(spec.extract.call(record), spec.type) }
        end
        encode(payload)
      end

      def apply(scope, cursor, specs: [], table_name:, id_dir: :asc)
        return scope if cursor.nil?
        return scope.offset(cursor["offset"]) if cursor.key?("offset")

        raw_vals = cursor["vals"] || []
        if raw_vals.size != specs.size
          raise ValidationError.new("Invalid pagination cursor")
        end

        typed_vals = specs.zip(raw_vals).map { |spec, val| deserialize_value(val, spec.type) }
        sql, binds = after_clause(specs, typed_vals, %("#{table_name}"."id"), cursor["id"], id_dir: id_dir)
        scope.where(sql, *binds)
      end

      def specs_for(kind, sort)
        return [] unless sort.is_a?(Hash) && sort["field"].present?

        field = sort["field"].to_s
        dir = sort["direction"].to_s == "desc" ? :desc : :asc
        model = MODELS.fetch(kind)

        if (custom_key = Rapport::Views::Query.extract_custom_key(field))
          cf = model.respond_to?(:active_custom_field) ? model.active_custom_field(custom_key) : nil
          return [] unless cf

          path = ActiveRecord::Base.connection.quote("$.#{cf.key}")
          sql = "json_extract(#{model.quoted_table_name}.custom_values, #{path})"
          return [ Spec.new(sql: sql, dir: dir, nulls: :last, type: :custom, extract: ->(r) { r.raw_custom_value(cf.key) }) ]
        end

        core_specs_for(kind, model, field, dir)
      end

      def core_specs_for(kind, model, field, dir)
        col = model.sort_column(field)
        nulls = dir == :asc ? :first : :last

        case [ kind, col ]
        when [ "contact", "name" ]
          [
            Spec.new(sql: '"contacts"."last_name"', dir: dir, nulls: nulls, type: :string, extract: ->(r) { r.last_name }),
            Spec.new(sql: '"contacts"."first_name"', dir: dir, nulls: nulls, type: :string, extract: ->(r) { r.first_name })
          ]
        when [ "contact", "company" ]
          [ Spec.new(sql: '"companies"."name"', dir: dir, nulls: nulls, type: :string, extract: ->(r) { r.company&.name }) ]
        when [ "deal", "contact" ]
          [
            Spec.new(sql: '"contacts"."last_name"', dir: dir, nulls: nulls, type: :string, extract: ->(r) { r.contact&.last_name }),
            Spec.new(sql: '"contacts"."first_name"', dir: dir, nulls: nulls, type: :string, extract: ->(r) { r.contact&.first_name })
          ]
        when [ "deal", "stage" ]
          [ Spec.new(sql: '"stages"."position"', dir: dir, nulls: nulls, type: :integer, extract: ->(r) { r.stage&.position }) ]
        when [ "deal", "owner" ], [ "contact", "owner" ], [ "company", "owner" ]
          [ Spec.new(sql: '"users"."name"', dir: dir, nulls: nulls, type: :string, extract: ->(r) { r.owner&.name }) ]
        when [ "deal", "expected_close_on" ]
          [ Spec.new(sql: '"deals"."expected_close_on"', dir: dir, nulls: :last, type: :date, extract: ->(r) { r.expected_close_on }) ]
        else
          type = column_type(model, col)
          [ Spec.new(sql: %("#{model.table_name}"."#{col}"), dir: dir, nulls: nulls, type: type, extract: ->(r) { r.public_send(col) }) ]
        end
      end

      def column_type(model, col)
        case model.columns_hash[col]&.type
        when :datetime then :datetime
        when :date then :date
        when :decimal, :float then :decimal
        when :integer then :integer
        else :string
        end
      end

      def after_clause(specs, values, id_sql, cursor_id, id_dir: :asc)
        if specs.empty?
          id_op = id_dir == :desc ? "<" : ">"
          return [ "#{id_sql} #{id_op} ?", [ cursor_id ] ]
        end

        spec = specs.first
        val = values.first
        tail_sql, tail_binds = after_clause(specs[1..], values[1..], id_sql, cursor_id, id_dir: id_dir)

        if val.nil?
          if spec.nulls == :first
            [ "((#{spec.sql} IS NULL AND (#{tail_sql})) OR #{spec.sql} IS NOT NULL)", tail_binds ]
          else
            [ "(#{spec.sql} IS NULL AND (#{tail_sql}))", tail_binds ]
          end
        else
          op = spec.dir == :desc ? "<" : ">"
          if spec.nulls == :last
            [ "((#{spec.sql} #{op} ?) OR (#{spec.sql} = ? AND (#{tail_sql})) OR #{spec.sql} IS NULL)", [ val, val, *tail_binds ] ]
          else
            [ "((#{spec.sql} #{op} ?) OR (#{spec.sql} = ? AND (#{tail_sql})))", [ val, val, *tail_binds ] ]
          end
        end
      end

      def serialize_value(val, type)
        return nil if val.nil?

        case type
        when :datetime then val.utc.iso8601(6)
        when :date then val.iso8601
        when :decimal then val.to_s("F")
        else val
        end
      end

      def deserialize_value(val, type)
        return nil if val.nil?

        case type
        when :datetime then Time.iso8601(val.to_s).utc
        when :date then Date.iso8601(val.to_s)
        when :decimal then BigDecimal(val.to_s)
        when :integer then Integer(val)
        else val
        end
      rescue ArgumentError, TypeError
        raise ValidationError.new("Invalid pagination cursor")
      end
    end
  end
end
