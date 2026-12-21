module Rapport
  module Packs
    # Validates views.yml, templates/, schedules.yml and sample/ for Validator.
    class ContentValidator
      def initialize(pack, pack_field_keys, errors, check_db: false)
        @pack = pack
        @pack_field_keys = pack_field_keys
        @errors = errors
        @check_db = check_db
      end

      def validate
        validate_views unless @pack.views.nil?
        validate_templates
        validate_schedules unless @pack.schedules.nil?
        validate_samples
      end

      private
        def add_error(file, path, message)
          prefix = path.present? ? "#{file}: #{path}" : file
          @errors << "#{prefix}: #{message}"
        end

        def check_unknown_keys(file, path, hash, allowed)
          (hash.keys.map(&:to_s) - allowed).each do |extra|
            key_path = path.present? ? "#{path}.#{extra}" : extra
            add_error(file, key_path, "unknown key")
          end
        end

        def check_length(file, path, value, max: ApplicationRecord::SHORT_TEXT_MAX)
          return unless value.is_a?(String) && value.length > max

          add_error(file, path, "is too long (maximum is #{max} characters)")
        end

        def validate_views
          data = @pack.views
          unless data.is_a?(Hash)
            add_error("views.yml", nil, "must be a YAML mapping keyed by record type")
            return
          end

          data.each do |type_key, list|
            record_type = Schema::RECORD_TYPE_MAP[type_key.to_s]
            unless record_type
              add_error("views.yml", type_key.to_s, "must be one of #{Schema::RECORD_TYPE_MAP.keys.join(', ')}")
              next
            end

            unless list.is_a?(Array)
              add_error("views.yml", type_key.to_s, "must be a list of views")
              next
            end

            seen = {}
            list.each_with_index do |view, idx|
              validate_view_entry(type_key.to_s, record_type, view, idx, seen)
            end
          end
        end

        def validate_view_entry(type_key, record_type, view, idx, seen)
          path = "#{type_key}[#{idx}]"
          unless view.is_a?(Hash)
            add_error("views.yml", path, "must be a mapping")
            return
          end

          check_unknown_keys("views.yml", path, view, Schema::VIEW_KEYS)

          vkey = view["key"]
          if !vkey.is_a?(String) || !Schema::VIEW_KEY_FORMAT.match?(vkey)
            add_error("views.yml", "#{path}.key", "must use lowercase letters, numbers, hyphens, or underscores")
          elsif seen[vkey]
            add_error("views.yml", "#{path}.key", "duplicate view key #{vkey.inspect}")
          else
            check_length("views.yml", "#{path}.key", vkey)
            seen[vkey] = true
          end

          if !view["name"].is_a?(String) || view["name"].strip.empty?
            add_error("views.yml", "#{path}.name", "is required and must be a non-empty string")
          else
            check_length("views.yml", "#{path}.name", view["name"])
          end

          extra = @pack_field_keys[record_type]
          validate_view_filters(path, record_type, view["filters"], extra) if view.key?("filters") && !view["filters"].nil?
          validate_view_sort(path, record_type, view["sort"], extra) if view.key?("sort") && !view["sort"].nil?
          validate_view_columns(path, record_type, view["columns"], extra) if view.key?("columns") && !view["columns"].nil?
          validate_view_group_by(path, record_type, view["group_by"], extra) if view.key?("group_by") && !view["group_by"].nil?
        end

        def validate_view_group_by(path, record_type, group_by, extra)
          return if group_by.is_a?(String) && Views::Grouping.valid?(record_type, group_by, extra_custom_keys: extra)

          add_error("views.yml", "#{path}.group_by", "unknown group field #{group_by.inspect} for #{record_type}")
        end

        def validate_view_filters(path, record_type, filters, extra)
          unless filters.is_a?(Array)
            add_error("views.yml", "#{path}.filters", "must be a list")
            return
          end

          filters.each_with_index do |f, i|
            fp = "#{path}.filters[#{i}]"
            unless f.is_a?(Hash)
              add_error("views.yml", fp, "must be a mapping")
              next
            end

            check_unknown_keys("views.yml", fp, f, Schema::FILTER_KEYS)
            unless Views::Query.valid_filter_field?(record_type, f["field"], extra_custom_keys: extra)
              add_error("views.yml", "#{fp}.field", "unknown field #{f['field'].inspect} for #{record_type}")
            end

            op = f["op"]
            if !op.is_a?(String) || !SavedView::OPS.include?(op)
              add_error("views.yml", "#{fp}.op", "must be one of #{SavedView::OPS.join(', ')}")
            elsif !SavedView::VALUELESS_OPS.include?(op) && f["value"].to_s.strip.empty?
              add_error("views.yml", "#{fp}.value", "is required for op #{op.inspect}")
            elsif (token_error = Views::Tokens.error(record_type, f["field"], op, f["value"], custom_type: pack_field_type(record_type)))
              add_error("views.yml", "#{fp}.value", token_error)
            end
          end
        end

        # The type of a custom field this pack defines, by key.
        def pack_field_type(record_type)
          type_key = Schema::RECORD_TYPE_MAP.key(record_type)
          fields = @pack.fields.is_a?(Hash) ? Array(@pack.fields[type_key]) : []
          ->(key) { fields.find { |f| f.is_a?(Hash) && f["key"] == key }&.dig("type") }
        end

        def validate_view_sort(path, record_type, sort, extra)
          unless sort.is_a?(Hash)
            add_error("views.yml", "#{path}.sort", "must be a mapping")
            return
          end

          check_unknown_keys("views.yml", "#{path}.sort", sort, Schema::SORT_KEYS)
          unless Views::Query.valid_sort_field?(record_type, sort["field"], extra_custom_keys: extra)
            add_error("views.yml", "#{path}.sort.field", "unknown sort field #{sort['field'].inspect} for #{record_type}")
          end
          unless SavedView::DIRECTIONS.include?(sort["direction"].to_s)
            add_error("views.yml", "#{path}.sort.direction", "must be asc or desc")
          end
        end

        def validate_view_columns(path, record_type, columns, extra)
          unless columns.is_a?(Array)
            add_error("views.yml", "#{path}.columns", "must be a list")
            return
          end

          columns.each_with_index do |col, i|
            unless Views::Query.valid_column?(record_type, col, extra_custom_keys: extra)
              add_error("views.yml", "#{path}.columns[#{i}]", "unknown column #{col.inspect} for #{record_type}")
            end
          end
        end

        def validate_templates
          seen = {}
          Array(@pack.templates).each do |tpl|
            file = tpl["file"]
            key = tpl["key"]
            front = tpl["front"]

            if !Schema::TEMPLATE_KEY_FORMAT.match?(key)
              add_error(file, "filename", "template key #{key.inspect} must use lowercase letters, numbers, hyphens, or underscores")
            elsif seen[key]
              add_error(file, "filename", "duplicate template key #{key.inspect}")
            else
              check_length(file, "filename", key)
              seen[key] = true
            end

            unless front.is_a?(Hash)
              add_error(file, "front_matter", "must be a YAML mapping")
              next
            end

            check_unknown_keys(file, nil, front, Schema::TEMPLATE_KEYS)

            if !front["name"].is_a?(String) || front["name"].strip.empty?
              add_error(file, "name", "is required and must be a non-empty string")
            else
              check_length(file, "name", front["name"])
            end

            if front.key?("subject")
              if !front["subject"].is_a?(String) || front["subject"].strip.empty?
                add_error(file, "subject", "must be a non-empty string when given")
              else
                check_length(file, "subject", front["subject"])
              end
            end

            unless front["kind"].is_a?(String) && MessageTemplate::KINDS.include?(front["kind"])
              add_error(file, "kind", "must be one of #{MessageTemplate::KINDS.join(', ')}")
            end

            if tpl["body"].to_s.strip.empty?
              add_error(file, "body", "template body cannot be empty")
            else
              check_length(file, "body", tpl["body"].to_s, max: ApplicationRecord::LONG_TEXT_MAX)
            end
          end
        end

        def validate_schedules
          list = @pack.schedules
          unless list.is_a?(Array)
            add_error("schedules.yml", nil, "must be a YAML list")
            return
          end

          seen = {}
          list.each_with_index do |schedule, idx|
            validate_schedule_entry(schedule, idx, seen)
          end
        end

        def validate_schedule_entry(schedule, idx, seen)
          path = "[#{idx}]"
          unless schedule.is_a?(Hash)
            add_error("schedules.yml", path, "must be a mapping")
            return
          end

          check_unknown_keys("schedules.yml", path, schedule, Schema::SCHEDULE_KEYS)

          skey = schedule["key"]
          if !skey.is_a?(String) || !Schema::SCHEDULE_KEY_FORMAT.match?(skey)
            add_error("schedules.yml", "#{path}.key", "must use lowercase letters, numbers, hyphens, or underscores, starting with a letter")
          elsif seen[skey]
            add_error("schedules.yml", "#{path}.key", "duplicate schedule key #{skey.inspect}")
          else
            check_length("schedules.yml", "#{path}.key", skey)
            seen[skey] = true
          end

          if !schedule["name"].is_a?(String) || schedule["name"].strip.empty?
            add_error("schedules.yml", "#{path}.name", "is required and must be a non-empty string")
          else
            check_length("schedules.yml", "#{path}.name", schedule["name"])
          end

          unless schedule["start"].is_a?(String) && Schema::SCHEDULE_STARTS.include?(schedule["start"])
            add_error("schedules.yml", "#{path}.start", "must be one of #{Schema::SCHEDULE_STARTS.join(', ')}")
          end

          steps = schedule["steps"]
          if !steps.is_a?(Array) || steps.empty?
            add_error("schedules.yml", "#{path}.steps", "must be a non-empty list")
            return
          end
          if steps.size > TaskSchedule::MAX_STEPS
            add_error("schedules.yml", "#{path}.steps", "can have at most #{TaskSchedule::MAX_STEPS} steps")
          end

          steps.each_with_index { |step, j| validate_schedule_step(step, "#{path}.steps[#{j}]") }
        end

        def validate_schedule_step(step, path)
          unless step.is_a?(Hash)
            add_error("schedules.yml", path, "must be a mapping")
            return
          end

          check_unknown_keys("schedules.yml", path, step, Schema::SCHEDULE_STEP_KEYS)

          day = step["day"]
          unless day.is_a?(Integer) && day.between?(0, TaskSchedule::MAX_DAY)
            add_error("schedules.yml", "#{path}.day", "must be a whole number from 0 to #{TaskSchedule::MAX_DAY}")
          end

          if !step["title"].is_a?(String) || step["title"].strip.empty?
            add_error("schedules.yml", "#{path}.title", "is required and must be a non-empty string")
          else
            check_length("schedules.yml", "#{path}.title", step["title"])
          end

          return unless step.key?("template")

          template = step["template"]
          if !template.is_a?(String) || !Schema::TEMPLATE_KEY_FORMAT.match?(template)
            add_error("schedules.yml", "#{path}.template", "must be a template key")
          elsif !known_template_keys.include?(template)
            where = @check_db ? "this pack's templates/ or the installed templates" : "this pack's templates/"
            add_error("schedules.yml", "#{path}.template", "unknown template #{template.inspect} (not in #{where})")
          end
        end

        # Template keys a schedule step may name: the pack's own, and with a
        # database check the templates already installed.
        def known_template_keys
          @known_template_keys ||= begin
            keys = Array(@pack.templates).filter_map { |t| t["key"] if t.is_a?(Hash) }
            keys.concat(MessageTemplate.pluck(:key)) if @check_db
            keys.to_set
          end
        end

        def validate_samples
          return unless @pack.samples.is_a?(Hash)

          @pack.samples.each do |filename, entry|
            case filename
            when "tasks.csv" then validate_sample_tasks(entry)
            when "activities.csv" then validate_sample_activities(entry)
            else validate_sample_records(entry)
            end
          end
        end

        def validate_sample_records(entry)
          file = entry["file"]
          headers = Array(entry["headers"]).map { |h| h.to_s.strip }
          unless headers.include?("external_id")
            add_error(file, "external_id", "CSV must include an external_id column")
          end

          Array(entry["rows"]).each_with_index do |row, idx|
            if row["external_id"].to_s.strip.empty?
              add_error(file, "row[#{idx}].external_id", "cannot be blank")
            end
          end
        end

        def validate_sample_tasks(entry)
          file = entry["file"]
          headers = Array(entry["headers"]).map { |h| h.to_s.strip }
          %w[title due_on].each do |col|
            add_error(file, col, "CSV must include a #{col} column") unless headers.include?(col)
          end

          Array(entry["rows"]).each_with_index do |row, idx|
            add_error(file, "row[#{idx}].title", "cannot be blank") if row["title"].to_s.strip.empty?
            add_error(file, "row[#{idx}].due_on", "cannot be blank") if row["due_on"].to_s.strip.empty?
            stype = row["subject_type"].to_s.strip
            next if stype.empty?

            unless Task::SUBJECT_TYPES.include?(stype)
              add_error(file, "row[#{idx}].subject_type", "must be one of #{Task::SUBJECT_TYPES.join(', ')}")
            end
            if row["subject_external_id"].to_s.strip.empty?
              add_error(file, "row[#{idx}].subject_external_id", "cannot be blank when subject_type is set")
            end
          end
        end

        def validate_sample_activities(entry)
          file = entry["file"]
          headers = Array(entry["headers"]).map { |h| h.to_s.strip }
          %w[subject_type subject_external_id kind body occurred_on].each do |col|
            add_error(file, col, "CSV must include a #{col} column") unless headers.include?(col)
          end

          Array(entry["rows"]).each_with_index do |row, idx|
            %w[subject_type subject_external_id kind body occurred_on].each do |col|
              add_error(file, "row[#{idx}].#{col}", "cannot be blank") if row[col].to_s.strip.empty?
            end
            stype = row["subject_type"].to_s.strip
            if stype.present? && !Activity::SUBJECT_TYPES.include?(stype)
              add_error(file, "row[#{idx}].subject_type", "must be one of #{Activity::SUBJECT_TYPES.join(', ')}")
            end
            kind = row["kind"].to_s.strip
            if kind.present? && !Activity::KINDS.include?(kind)
              add_error(file, "row[#{idx}].kind", "must be one of #{Activity::KINDS.join(', ')}")
            end
          end
        end
    end
  end
end
