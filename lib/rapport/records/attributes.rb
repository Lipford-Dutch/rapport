module Rapport
  module Records
    # Allow-listed attribute extraction, strict key validation, and coercion for
    # each record type. Business rules and validations stay in the ActiveRecord models.
    module Attributes
      ALLOWED = {
        "contact" => %w[first_name last_name email phone title notes company_id owner_id external_id].freeze,
        "company" => %w[name website phone address notes owner_id external_id].freeze,
        "deal" => %w[name contact_id company_id value owner_id pipeline_id stage_id expected_close_on external_id].freeze,
        "task" => %w[title due_on due_time notes owner_id subject_type subject_id].freeze,
        "activity" => %w[subject_type subject_id kind body occurred_at].freeze
      }.freeze

      EXTENSIBLE_MODELS = {
        "contact" => "Contact",
        "company" => "Company",
        "deal" => "Deal"
      }.freeze

      DEAL_CLOSE_KEYS = %w[status closed_at lost_reason].freeze
      DEAL_STAGE_KEYS = %w[stage_id stage_key pipeline_id pipeline_key].freeze

      SUBJECT_TYPES = {
        "contact" => "Contact",
        "contacts" => "Contact",
        "Contact" => "Contact",
        "company" => "Company",
        "companies" => "Company",
        "Company" => "Company",
        "deal" => "Deal",
        "deals" => "Deal",
        "Deal" => "Deal"
      }.freeze

      SUBJECT_MODELS = {
        "Contact" => Contact,
        "Company" => Company,
        "Deal" => Deal
      }.freeze

      module_function

      def normalize_subject_type(value)
        return nil if value.nil? || value.to_s.strip.empty?

        SUBJECT_TYPES.fetch(value.to_s.strip, value.to_s.strip)
      end

      def find_subject!(subject_type, subject_id)
        canonical = SUBJECT_TYPES[subject_type.to_s.strip]
        model = SUBJECT_MODELS[canonical]
        raise ValidationError.new("Subject type must be Contact, Company, or Deal") unless model

        id = parse_id(subject_id)
        record = id && model.find_by(id: id)
        raise NotFound.new("#{canonical} ##{subject_id} not found") unless record

        record
      end

      def parse_id(raw)
        return raw if raw.is_a?(Integer) && raw.positive?

        str = raw.to_s.strip
        return nil unless /\A\d+\z/.match?(str)

        str.to_i
      end

      def assign_for_create(record, type, raw_attrs, actor:, agent_name: nil)
        attrs = stringify_attrs(raw_attrs)
        validate_keys!(type, attrs, mode: :create)
        permitted = extract_permitted(type, attrs)

        case type
        when "deal"
          permitted["owner_id"] = actor.id if permitted["owner_id"].blank?
          apply_deal_stage_defaults(permitted, attrs)
          record.stage_changed_by = actor
          record.stage_changed_by_agent = agent_name
        when "task"
          permitted["owner_id"] = actor.id if permitted["owner_id"].blank?
          normalize_subject_attrs(permitted)
        when "activity"
          normalize_subject_attrs(permitted)
          permitted["user_id"] = actor.id
          permitted["agent_name"] = agent_name if agent_name.present?
        end

        record.assign_attributes(permitted)
        assign_extensions(record, attrs)
      end

      def assign_for_update(record, type, raw_attrs)
        attrs = stringify_attrs(raw_attrs)
        validate_keys!(type, attrs, mode: :update)
        permitted = extract_permitted(type, attrs)
        normalize_subject_attrs(permitted) if type == "task"

        record.assign_attributes(permitted)
        assign_extensions(record, attrs)
      end

      def validate_keys!(type, attrs, mode:)
        errors = []
        allowed = settable_keys(type, mode)

        attrs.each_key do |key|
          next if allowed.include?(key)

          errors << rejected_key_message(type, key, mode: mode)
        end

        validate_custom_keys!(type, attrs["custom"], errors) if attrs.key?("custom") && EXTENSIBLE_MODELS.key?(type)
        validate_tags!(attrs["tags"], errors) if attrs.key?("tags") && EXTENSIBLE_MODELS.key?(type)

        raise ValidationError.new(errors) if errors.any?
      end

      def settable_keys(type, mode)
        keys = ALLOWED.fetch(type).dup
        if type == "deal"
          if mode == :create
            keys.concat(%w[stage_key pipeline_key])
          else
            keys -= %w[stage_id pipeline_id]
          end
        elsif type == "activity" && mode == :update
          keys -= %w[subject_type subject_id]
        end
        keys.concat(%w[custom tags]) if EXTENSIBLE_MODELS.key?(type)
        keys
      end

      def rejected_key_message(type, key, mode:)
        return "archived_at cannot be set (archiving is not available to agents)" if key == "archived_at"
        return "custom_values cannot be set directly (pass custom field values under 'custom')" if key == "custom_values"

        if type == "deal" && DEAL_CLOSE_KEYS.include?(key)
          return "#{key} cannot be set directly (use close_deal or 'bin/rapport deals win|lose')"
        end

        if type == "deal" && mode == :update && DEAL_STAGE_KEYS.include?(key)
          return "#{key} cannot be updated directly (use move_deal_stage or 'bin/rapport deals move')"
        end

        if type == "activity" && mode == :update && %w[subject_type subject_id].include?(key)
          return "#{key} cannot be updated on an existing activity"
        end

        if type == "task" && key == "completed_at"
          return "completed_at cannot be set directly (use complete_task or 'bin/rapport tasks complete')"
        end

        return "custom fields are not supported on #{type}" if key == "custom"
        return "tags are not supported on #{type}" if key == "tags"

        "#{key} is not a settable field on #{type}"
      end

      def hash_like?(value)
        value.is_a?(Hash) || value.is_a?(ActionController::Parameters)
      end

      def validate_custom_keys!(type, raw_custom, errors)
        return if raw_custom.nil?

        unless hash_like?(raw_custom)
          errors << "custom must be an object of key/value pairs"
          return
        end

        model_name = EXTENSIBLE_MODELS.fetch(type)
        all_fields = CustomField.for_record_type(model_name).ordered.to_a
        active_keys = all_fields.select(&:active?).map(&:key)
        retired_keys = all_fields.select(&:retired?).map(&:key)

        raw_custom.to_h.each_key do |raw_key|
          key = raw_key.to_s
          next if active_keys.include?(key)

          if retired_keys.include?(key)
            errors << "custom field '#{key}' is retired and cannot be set"
          else
            valid = active_keys.any? ? active_keys.join(", ") : "none"
            errors << "unknown custom field '#{key}' for #{type} (valid keys: #{valid})"
          end
        end
      end

      def validate_tags!(raw_tags, errors)
        return if raw_tags.nil? || raw_tags.is_a?(String)
        return if raw_tags.is_a?(Array) && raw_tags.all? { |item| item.is_a?(String) }

        errors << "tags must be an array of strings or a comma-separated string"
      end

      def stringify_attrs(raw_attrs)
        return {} if raw_attrs.nil?
        raise ValidationError.new("Attributes must be a JSON object") unless hash_like?(raw_attrs)

        raw_attrs.to_h.transform_keys(&:to_s)
      end

      def extract_permitted(type, attrs)
        allowed = ALLOWED.fetch(type)
        attrs.slice(*allowed)
      end

      def assign_extensions(record, attrs)
        if record.respond_to?(:custom_fields=) && attrs.key?("custom") && hash_like?(attrs["custom"])
          record.custom_fields = attrs["custom"]
        end

        if record.respond_to?(:tag_list=) && attrs.key?("tags")
          record.tag_list = attrs["tags"]
        end
      end

      def normalize_subject_attrs(permitted)
        return unless permitted.key?("subject_type")

        permitted["subject_type"] = normalize_subject_type(permitted["subject_type"])
      end

      def blank_id?(raw)
        raw.nil? || (raw.is_a?(String) && raw.strip.empty?)
      end

      def apply_deal_stage_defaults(permitted, attrs)
        pipeline = resolve_pipeline(permitted["pipeline_id"], attrs["pipeline_key"])
        stage_key = attrs["stage_key"].to_s.strip.presence

        if stage_key
          target_pipeline = pipeline || Pipeline.current
          stage = target_pipeline&.stages&.find_by(key: stage_key)
          raise ValidationError.new("Stage '#{stage_key}' not found") unless stage

          permitted["stage_id"] = stage.id
          permitted["pipeline_id"] = stage.pipeline_id
        elsif !blank_id?(permitted["stage_id"])
          id = parse_id(permitted["stage_id"])
          stage = id && Stage.find_by(id: id)
          raise ValidationError.new("Stage #{permitted['stage_id']} not found") unless stage

          permitted["stage_id"] = stage.id
          permitted["pipeline_id"] = pipeline ? pipeline.id : stage.pipeline_id
        else
          target_pipeline = pipeline || Pipeline.current
          if (first_stage = target_pipeline&.offered_stages&.first)
            permitted["stage_id"] = first_stage.id
            permitted["pipeline_id"] = pipeline ? pipeline.id : first_stage.pipeline_id
          end
        end
      end

      # A pipeline that was named but does not exist is an error, never a
      # reason to fall back to the main pipeline.
      def resolve_pipeline(pipeline_id, pipeline_key)
        if !blank_id?(pipeline_id)
          id = parse_id(pipeline_id)
          (id && Pipeline.find_by(id: id)) || raise(ValidationError.new("Pipeline #{pipeline_id} not found"))
        elsif pipeline_key.present?
          key = pipeline_key.to_s.strip
          Pipeline.find_by(key: key) || raise(ValidationError.new("Pipeline '#{key}' not found"))
        end
      end
    end
  end
end
