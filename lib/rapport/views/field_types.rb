module Rapport
  module Views
    # Field kinds, natural conditions, and selectable options for filter controls.
    # Shared by the list filter menu, the saved-view form, and filter validation.
    module FieldTypes
      RELATIVE_DATES = [
        [ "Today", "@today" ],
        [ "Yesterday", "@today-1" ],
        [ "3 days ago", "@today-3" ],
        [ "7 days ago", "@today-7" ],
        [ "30 days ago", "@today-30" ],
        [ "In 7 days", "@today+7" ],
        [ "In 30 days", "@today+30" ]
      ].freeze

      OPS_BY_KIND = {
        text: [
          [ "is", "eq" ],
          [ "is not", "not_eq" ],
          [ "contains", "contains" ],
          [ "is empty", "is_empty" ],
          [ "is present", "is_present" ]
        ],
        number: [
          [ "is", "eq" ],
          [ "is not", "not_eq" ],
          [ "is greater than", "gt" ],
          [ "is less than", "lt" ],
          [ "is empty", "is_empty" ],
          [ "is present", "is_present" ]
        ],
        date: [
          [ "is", "eq" ],
          [ "is before", "lt" ],
          [ "is after", "gt" ],
          [ "is empty", "is_empty" ],
          [ "is present", "is_present" ]
        ],
        datetime: [
          [ "is", "eq" ],
          [ "is before", "lt" ],
          [ "is after", "gt" ],
          [ "is empty", "is_empty" ],
          [ "is present", "is_present" ]
        ],
        stage: [
          [ "is", "eq" ],
          [ "is not", "not_eq" ],
          [ "is empty", "is_empty" ],
          [ "is present", "is_present" ]
        ],
        member: [
          [ "is", "eq" ],
          [ "is not", "not_eq" ],
          [ "is empty", "is_empty" ],
          [ "is present", "is_present" ]
        ],
        tag: [
          [ "is", "eq" ],
          [ "is not", "not_eq" ],
          [ "is empty", "is_empty" ],
          [ "is present", "is_present" ]
        ],
        select: [
          [ "is", "eq" ],
          [ "is not", "not_eq" ],
          [ "is empty", "is_empty" ],
          [ "is present", "is_present" ]
        ],
        pipeline: [
          [ "is", "eq" ],
          [ "is not", "not_eq" ]
        ],
        status: [
          [ "is", "eq" ],
          [ "is not", "not_eq" ]
        ],
        checkbox: [
          [ "is", "eq" ],
          [ "is empty", "is_empty" ],
          [ "is present", "is_present" ]
        ]
      }.freeze

      module_function

      def kind_for(record_type, field)
        name = field.to_s
        return :tag if name == "tag"

        if (key = Query.extract_custom_key(name))
          cf = CustomField.find_cached(record_type.to_s, key)
          return custom_kind(cf)
        end

        meta = Query::CORE_FILTER_FIELDS.dig(record_type.to_s, name)
        return :text unless meta
        return :stage if meta[:assoc] == :stage
        return :member if meta[:assoc] == :owner
        return :pipeline if meta[:assoc] == :pipeline
        return :status if name == "status"

        case meta[:type]
        when :number then :number
        when :date then :date
        when :datetime then :datetime
        else :text
        end
      end

      def custom_kind(field)
        return :text unless field

        case field.field_type
        when "date" then :date
        when "number", "currency" then :number
        when "select", "multi_select" then :select
        when "checkbox" then :checkbox
        else :text
        end
      end

      def ops_for(kind)
        OPS_BY_KIND.fetch(kind.to_sym, OPS_BY_KIND[:text])
      end

      def options_for(record_type, field, pipeline: nil, tags: nil, users: nil, pipelines: nil)
        kind = kind_for(record_type, field)
        case kind
        when :date, :datetime
          RELATIVE_DATES
        when :stage
          stage_options(pipeline: pipeline, pipelines: pipelines)
        when :member
          [ [ "Me", Tokens::ME ] ] + (users || User.active.order(:name, :id)).map { |u| [ u.name, u.name ] }
        when :pipeline
          (pipelines || Pipeline.active.ordered).map { |p| [ p.name, p.key ] }
        when :status
          Deal::STATUSES.map { |s| [ s.capitalize, s ] }
        when :tag
          tag_list = tags || Tag.joins(:taggings).where(taggings: { taggable_type: record_type.to_s }).distinct.ordered
          tag_list.map { |t| [ t.name, t.name ] }
        when :select
          cf = CustomField.find_cached(record_type.to_s, Query.extract_custom_key(field))
          cf ? Array(cf.options).map { |o| [ o, o ] } : []
        when :checkbox
          [ [ "Yes", "true" ], [ "No", "false" ] ]
        else
          []
        end
      end

      def schema_for(record_type, pipeline: nil, tags: nil, users: nil, pipelines: nil)
        loaded_users = users
        loaded_pipelines = pipelines
        loaded_tags = tags

        Query.filter_fields_for(record_type).each_with_object({}) do |(_label, field), map|
          kind = kind_for(record_type, field)
          loaded_users ||= User.active.order(:name, :id).to_a if kind == :member
          loaded_pipelines ||= Pipeline.active.ordered.includes(:stages).to_a if kind == :pipeline || (kind == :stage && pipeline.nil?)
          loaded_tags ||= Tag.joins(:taggings).where(taggings: { taggable_type: record_type.to_s }).distinct.ordered.to_a if kind == :tag

          map[field] = {
            kind: kind.to_s,
            ops: ops_for(kind),
            options: options_for(
              record_type, field,
              pipeline: pipeline,
              tags: loaded_tags,
              users: loaded_users,
              pipelines: loaded_pipelines
            )
          }
        end
      end

      def stage_options(pipeline: nil, pipelines: nil)
        return pipeline.offered_stages.map { |s| [ s.name, s.key ] } if pipeline

        active = pipelines || Pipeline.active.ordered.includes(:stages).to_a
        return [] if active.empty?
        return active.first.offered_stages.map { |s| [ s.name, s.key ] } if active.size == 1

        active.flat_map do |p|
          p.offered_stages.map { |s| [ "#{s.name} (#{p.name})", s.key ] }
        end
      end
    end
  end
end
