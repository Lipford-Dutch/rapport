module Rapport
  module Records
    # Allow-listed attribute extraction and coercion for each record type.
    # Business rules and validations stay in the ActiveRecord models.
    module Attributes
      ALLOWED = {
        "contact" => %w[first_name last_name email phone title notes company_id external_id].freeze,
        "company" => %w[name website phone address notes external_id].freeze,
        "deal" => %w[name contact_id company_id value owner_id pipeline_id stage_id external_id].freeze,
        "task" => %w[title due_on owner_id subject_type subject_id].freeze,
        "activity" => %w[subject_type subject_id kind body occurred_at].freeze
      }.freeze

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
        permitted = extract_permitted(type, attrs)

        case type
        when "deal"
          permitted["owner_id"] = actor.id if permitted["owner_id"].blank?
          apply_deal_stage_defaults(permitted, attrs)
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
        permitted = extract_permitted(type, attrs)
        permitted.delete("stage_id") if type == "deal"
        permitted.delete("pipeline_id") if type == "deal"
        normalize_subject_attrs(permitted) if %w[task activity].include?(type)

        record.assign_attributes(permitted)
        assign_extensions(record, attrs)
      end

      def stringify_attrs(raw_attrs)
        return {} unless raw_attrs.respond_to?(:to_h)

        raw_attrs.to_h.transform_keys(&:to_s)
      end

      def extract_permitted(type, attrs)
        allowed = ALLOWED.fetch(type)
        attrs.slice(*allowed)
      end

      def assign_extensions(record, attrs)
        if record.respond_to?(:custom_fields=) && attrs.key?("custom") && attrs["custom"].respond_to?(:to_h)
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

      def apply_deal_stage_defaults(permitted, attrs)
        pipeline = resolve_pipeline(permitted["pipeline_id"], attrs["pipeline_key"])
        stage_key = attrs["stage_key"].to_s.strip.presence

        if stage_key
          target_pipeline = pipeline || Pipeline.current
          stage = target_pipeline&.stages&.find_by(key: stage_key)
          raise ValidationError.new("Stage '#{stage_key}' not found") unless stage

          permitted["stage_id"] = stage.id
          permitted["pipeline_id"] = stage.pipeline_id
        elsif permitted["stage_id"].blank?
          target_pipeline = pipeline || Pipeline.current
          if (first_stage = target_pipeline&.stages&.first)
            permitted["stage_id"] = first_stage.id
            permitted["pipeline_id"] ||= first_stage.pipeline_id
          end
        end
      end

      def resolve_pipeline(pipeline_id, pipeline_key)
        if pipeline_id.present?
          Pipeline.find_by(id: pipeline_id)
        elsif pipeline_key.present?
          Pipeline.find_by(key: pipeline_key.to_s.strip)
        end
      end
    end
  end
end
