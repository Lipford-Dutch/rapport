module Rapport
  module Packs
    # Validates a loaded Pack and returns every error at once, each naming the
    # file and key path (e.g. "fields.yml: contact[2].type: must be one of ...").
    class Validator
      def self.validate(pack, check_db: false)
        new(pack, check_db: check_db).validate
      end

      def initialize(pack, check_db: false)
        @pack = pack
        @check_db = check_db
        @errors = Array(pack.load_errors).dup
        @pack_field_keys = Hash.new { |h, k| h[k] = [] }
      end

      def validate
        validate_meta
        validate_pipelines unless @pack.pipelines.nil?
        validate_fields unless @pack.fields.nil?
        ContentValidator.new(@pack, @pack_field_keys, @errors, check_db: @check_db).validate
        @errors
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

        def validate_meta
          meta = @pack.meta
          return if meta.nil?

          unless meta.is_a?(Hash)
            add_error("pack.yml", nil, "must be a YAML mapping")
            return
          end

          check_unknown_keys("pack.yml", nil, meta, Schema::PACK_KEYS)

          name = meta["name"]
          if !name.is_a?(String) || !Schema::NAME_FORMAT.match?(name)
            add_error("pack.yml", "name", "must be lowercase kebab-case (e.g. my-pack)")
          else
            check_length("pack.yml", "name", name)
          end

          version = meta["version"]
          if !version.is_a?(String) || !Schema::VERSION_FORMAT.match?(version)
            add_error("pack.yml", "version", "must be semantic MAJOR.MINOR.PATCH (e.g. 1.0.0)")
          end

          desc = meta["description"]
          if !desc.is_a?(String) || desc.strip.empty?
            add_error("pack.yml", "description", "is required and must be a non-empty string")
          else
            check_length("pack.yml", "description", desc)
          end

          if meta["format"] != Schema::FORMAT_VERSION
            add_error("pack.yml", "format", "must be #{Schema::FORMAT_VERSION}")
          end

          if meta.key?("source_note") && !meta["source_note"].is_a?(String)
            add_error("pack.yml", "source_note", "must be a string")
          elsif meta["source_note"].is_a?(String)
            check_length("pack.yml", "source_note", meta["source_note"], max: ApplicationRecord::LONG_TEXT_MAX)
          end
        end

        def validate_pipelines
          list = @pack.pipelines
          unless list.is_a?(Array)
            add_error("pipelines.yml", nil, "must be a YAML list")
            return
          end

          seen_pipelines = {}
          primary_seen = false
          list.each_with_index do |pipeline, i|
            primary_seen = validate_pipeline_entry(pipeline, i, seen_pipelines, primary_seen)
          end
        end

        # A pipeline belongs to the pack that installed it; packs never merge
        # pipelines. A pack may carry another pack's pipeline only exactly as it
        # stands (an export of a setup with several packs does), since installing
        # it then changes nothing.
        def validate_pipeline_owner(p_path, pkey, entry)
          existing = Pipeline.includes(:stages).find_by(key: pkey)
          owner = existing&.pack_name
          return if owner.blank? || owner == @pack.name
          return if same_pipeline?(existing, entry)

          add_error("pipelines.yml", "#{p_path}.key",
            "pipeline #{pkey.inspect} belongs to the #{owner} pack; the #{@pack.name} pack must use its own pipeline key")
        end

        def same_pipeline?(existing, entry)
          stages = entry["stages"]
          return false unless stages.is_a?(Array) && stages.all?(Hash)

          existing.name == entry["name"] &&
            existing.stages.map { |s| [ s.key, s.name, s.hidden? ] } == stages.map { |s| [ s["key"], s["name"], s["hidden"] == true ] } &&
            existing.stages.zip(stages).all? do |s, given|
              (!given.key?("probability") || s.probability == given["probability"]) &&
                (!given.key?("rotting_days") || s.rotting_days == given["rotting_days"])
            end
        end

        def validate_pipeline_entry(pipeline, idx, seen_pipelines, primary_seen)
          p_path = "[#{idx}]"
          unless pipeline.is_a?(Hash)
            add_error("pipelines.yml", p_path, "must be a mapping")
            return primary_seen
          end

          check_unknown_keys("pipelines.yml", p_path, pipeline, Schema::PIPELINE_KEYS)

          pkey = pipeline["key"]
          if !pkey.is_a?(String) || !Schema::PIPELINE_KEY_FORMAT.match?(pkey)
            add_error("pipelines.yml", "#{p_path}.key", "must use lowercase letters, numbers, hyphens, or underscores")
          elsif seen_pipelines[pkey]
            add_error("pipelines.yml", "#{p_path}.key", "duplicate pipeline key #{pkey.inspect}")
          else
            check_length("pipelines.yml", "#{p_path}.key", pkey)
            seen_pipelines[pkey] = true
            validate_pipeline_owner(p_path, pkey, pipeline) if @check_db || Schema.table_available?(Pipeline)
          end

          if !pipeline["name"].is_a?(String) || pipeline["name"].strip.empty?
            add_error("pipelines.yml", "#{p_path}.name", "is required and must be a non-empty string")
          else
            check_length("pipelines.yml", "#{p_path}.name", pipeline["name"])
          end

          if pipeline.key?("primary")
            if ![ true, false ].include?(pipeline["primary"])
              add_error("pipelines.yml", "#{p_path}.primary", "must be true or false")
            elsif pipeline["primary"] == true
              if primary_seen
                add_error("pipelines.yml", "#{p_path}.primary", "only one pipeline can be primary")
              else
                primary_seen = true
              end
            end
          end

          stages = pipeline["stages"]
          if !stages.is_a?(Array) || stages.empty?
            add_error("pipelines.yml", "#{p_path}.stages", "must be a non-empty list")
            return primary_seen
          end

          seen_stages = {}
          stages.each_with_index do |stage, j|
            s_path = "#{p_path}.stages[#{j}]"
            unless stage.is_a?(Hash)
              add_error("pipelines.yml", s_path, "must be a mapping")
              next
            end

            check_unknown_keys("pipelines.yml", s_path, stage, Schema::STAGE_KEYS)
            skey = stage["key"]
            if !skey.is_a?(String) || !Schema::PIPELINE_KEY_FORMAT.match?(skey)
              add_error("pipelines.yml", "#{s_path}.key", "must use lowercase letters, numbers, hyphens, or underscores")
            elsif seen_stages[skey]
              add_error("pipelines.yml", "#{s_path}.key", "duplicate stage key #{skey.inspect}")
            else
              check_length("pipelines.yml", "#{s_path}.key", skey)
              seen_stages[skey] = true
            end

            if !stage["name"].is_a?(String) || stage["name"].strip.empty?
              add_error("pipelines.yml", "#{s_path}.name", "is required and must be a non-empty string")
            else
              check_length("pipelines.yml", "#{s_path}.name", stage["name"])
            end

            if stage.key?("hidden") && ![ true, false ].include?(stage["hidden"])
              add_error("pipelines.yml", "#{s_path}.hidden", "must be true or false")
            end
            if stage.key?("probability") && !stage["probability"].nil? &&
                !(stage["probability"].is_a?(Integer) && stage["probability"].between?(0, 100))
              add_error("pipelines.yml", "#{s_path}.probability", "must be a whole number from 0 to 100")
            end
            if stage.key?("rotting_days") && !stage["rotting_days"].nil? &&
                !(stage["rotting_days"].is_a?(Integer) && stage["rotting_days"].between?(1, Stage::MAX_ROTTING_DAYS))
              add_error("pipelines.yml", "#{s_path}.rotting_days", "must be a whole number of days from 1 to #{Stage::MAX_ROTTING_DAYS}")
            end
          end
          primary_seen
        end

        def validate_fields
          data = @pack.fields
          unless data.is_a?(Hash)
            add_error("fields.yml", nil, "must be a YAML mapping keyed by record type")
            return
          end

          data.each do |type_key, list|
            record_type = Schema::RECORD_TYPE_MAP[type_key.to_s]
            unless record_type
              add_error("fields.yml", type_key.to_s, "must be one of #{Schema::RECORD_TYPE_MAP.keys.join(', ')}")
              next
            end

            unless list.is_a?(Array)
              add_error("fields.yml", type_key.to_s, "must be a list of fields")
              next
            end

            seen = {}
            list.each_with_index do |field, idx|
              validate_field_entry(type_key.to_s, record_type, field, idx, seen)
            end
          end
        end

        def validate_field_entry(type_key, record_type, field, idx, seen)
          path = "#{type_key}[#{idx}]"
          unless field.is_a?(Hash)
            add_error("fields.yml", path, "must be a mapping")
            return
          end

          check_unknown_keys("fields.yml", path, field, Schema::FIELD_KEYS)

          fkey = field["key"]
          if !fkey.is_a?(String) || !Schema::FIELD_KEY_FORMAT.match?(fkey)
            add_error("fields.yml", "#{path}.key", "must use lowercase letters, numbers, and underscores, starting with a letter")
          elsif Schema.core_columns_for(record_type).include?(fkey)
            add_error("fields.yml", "#{path}.key", "#{fkey.inspect} is a core #{record_type.downcase} field and cannot be used as a custom field key")
          elsif seen[fkey]
            add_error("fields.yml", "#{path}.key", "duplicate field key #{fkey.inspect}")
          else
            check_length("fields.yml", "#{path}.key", fkey)
            seen[fkey] = true
            @pack_field_keys[record_type] << fkey
          end

          if !field["label"].is_a?(String) || field["label"].strip.empty?
            add_error("fields.yml", "#{path}.label", "is required and must be a non-empty string")
          else
            check_length("fields.yml", "#{path}.label", field["label"])
          end

          ftype = field["type"]
          unless ftype.is_a?(String) && CustomField::FIELD_TYPES.include?(ftype)
            add_error("fields.yml", "#{path}.type", "must be one of #{CustomField::FIELD_TYPES.join(', ')}")
          end

          validate_field_options(path, field, ftype)

          if field.key?("required") && ![ true, false ].include?(field["required"])
            add_error("fields.yml", "#{path}.required", "must be true or false")
          end

          if field.key?("group") && !field["group"].nil? && (!field["group"].is_a?(String) || field["group"].strip.empty?)
            add_error("fields.yml", "#{path}.group", "must be a non-empty string")
          elsif field["group"].is_a?(String)
            check_length("fields.yml", "#{path}.group", field["group"])
          end

          validate_field_against_db(path, record_type, fkey, ftype) if @check_db && fkey.is_a?(String) && ftype.is_a?(String)
        end

        def validate_field_options(path, field, ftype)
          if CustomField::CHOICE_TYPES.include?(ftype)
            opts = field["options"]
            if !opts.is_a?(Array) || opts.empty? || opts.any? { |o| !o.is_a?(String) || o.strip.empty? }
              add_error("fields.yml", "#{path}.options", "must be a non-empty list of strings for #{ftype} fields")
            else
              opts.each_with_index { |opt, i| check_length("fields.yml", "#{path}.options[#{i}]", opt) }
            end
          elsif field.key?("options") && !field["options"].nil? && field["options"] != []
            add_error("fields.yml", "#{path}.options", "is only allowed when type is select or multi_select")
          end
        end

        def validate_field_against_db(path, record_type, fkey, ftype)
          existing = CustomField.find_by(record_type: record_type, key: fkey)
          return unless existing && existing.field_type != ftype

          add_error(
            "fields.yml",
            "#{path}.type",
            "cannot change existing field #{fkey.inspect} from #{existing.field_type.inspect} to #{ftype.inspect}"
          )
        end
    end
  end
end
