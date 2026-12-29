require_relative "records/keyset"
require_relative "records/operations"

module Rapport
  # Shared plain-Ruby service layer for reading and writing CRM records.
  # Both bin/rapport CLI commands and the MCP server call this module;
  # business rules stay in the ActiveRecord models.
  module Records
    extend Operations
    class Error < StandardError
      attr_reader :messages, :code

      def initialize(messages, code: :error)
        @messages = Array(messages).map(&:to_s)
        @code = code
        super(@messages.join("; "))
      end
    end

    class NotFound < Error
      def initialize(message)
        super(message, code: :not_found)
      end
    end

    class Merged < NotFound
      attr_reader :record_type, :merged_id, :survivor_id

      def initialize(record_type:, merged_id:, survivor_id:)
        @record_type = record_type
        @merged_id = merged_id
        @survivor_id = survivor_id
        super("#{record_type} ##{merged_id} was merged into #{record_type} ##{survivor_id}")
        @code = :merged
      end
    end

    class UserNotFound < NotFound
    end

    class MissingActor < UserNotFound
      def initialize(message = "Acting user required (--as <email> or RAPPORT_USER)")
        super(message)
      end
    end

    class ValidationError < Error
      def initialize(messages)
        super(messages, code: :invalid)
      end
    end

    DEFAULT_LIMIT = 50
    MAX_LIMIT = 200
    DEFAULT_SEARCH_LIMIT = 20
    MAX_SEARCH_LIMIT = 50

    CANONICAL_TYPES = {
      "contact" => "contact",
      "contacts" => "contact",
      "company" => "company",
      "companies" => "company",
      "deal" => "deal",
      "deals" => "deal",
      "task" => "task",
      "tasks" => "task",
      "activity" => "activity",
      "activities" => "activity"
    }.freeze

    MODELS = {
      "contact" => Contact,
      "company" => Company,
      "deal" => Deal,
      "task" => Task,
      "activity" => Activity
    }.freeze

    module_function

    def canonical_type(type)
      CANONICAL_TYPES.fetch(type.to_s.strip.downcase) do
        raise ValidationError.new("Unknown record type: #{type}")
      end
    end

    # A User passed in is read again: a long-running caller (the MCP server)
    # holds one from its start, and the member may have been deactivated since.
    def resolve_user(actor)
      if actor.is_a?(User)
        current = actor.persisted? ? User.find_by(id: actor.id) : actor
        raise UserNotFound.new("User not found: #{actor.email_address}") unless current

        return validate_active_user!(current)
      end

      email = actor.to_s.strip.downcase
      raise MissingActor.new if email.empty?

      user = User.find_by(email_address: email)
      raise UserNotFound.new("User not found: #{actor}") unless user

      validate_active_user!(user)
    end

    # Rows plus notes for the reader (for example, "@me matches nothing").
    ListResult = Data.define(:rows, :notes, :has_more, :next_cursor) do
      def initialize(rows:, notes: [], has_more: false, next_cursor: nil)
        super
      end
    end

    def list(type, **options)
      list_result(type, **options).rows
    end

    # pipeline: a pipeline key (deals only, archived pipelines included);
    # actor: the member a saved view's @me means.
    def list_result(type, include_all: false, limit: DEFAULT_LIMIT, offset: 0, cursor: nil, subject_type: nil, subject_id: nil, view: nil, pipeline: nil, actor: nil)
      kind = canonical_type(type)
      bounded_limit = (limit.nil? ? DEFAULT_LIMIT : limit.to_i).clamp(1, MAX_LIMIT)
      bounded_offset = [ offset.to_i, 0 ].max
      user = actor.present? ? resolve_user(actor) : nil
      notes = []
      specs = []

      scope = list_scope(kind, include_all: include_all)
      scope = scope.where(pipeline_id: find_pipeline!(kind, pipeline).id) if pipeline.present?
      if view.present?
        scope, saved_sort, notes = apply_saved_view(kind, scope, view, user)
        specs = Keyset.specs_for(kind, saved_sort)
        scope = scope.order(:id) if specs.empty?
      else
        if kind == "activity" && subject_type.present?
          scope = scope.where(subject_type: Attributes.normalize_subject_type(subject_type))
          scope = scope.where(subject_id: Attributes.parse_id(subject_id)) if subject_id.present?
        end
        scope = scope.order(:id)
      end

      if cursor.present?
        scope = Keyset.apply(scope, cursor, specs: specs, table_name: MODELS.fetch(kind).table_name)
      elsif bounded_offset.positive?
        scope = scope.offset(bounded_offset)
      end

      fetched = scope.limit(bounded_limit + 1).to_a
      has_more = fetched.size > bounded_limit
      records = fetched.first(bounded_limit)
      next_cursor = has_more && records.last ? Keyset.cursor_for(records.last, specs: specs) : nil
      ListResult.new(rows: records.map(&:to_cli_hash), notes: notes, has_more: has_more, next_cursor: next_cursor)
    end

    def show(type, id)
      kind = canonical_type(type)
      find_record!(kind, id).to_cli_hash
    end

    def create(type, attrs, actor:, agent_name: nil)
      user = resolve_user(actor)
      kind = canonical_type(type)
      record = MODELS.fetch(kind).new
      Attributes.assign_for_create(record, kind, attrs, actor: user, agent_name: agent_name)
      record.save!
      record.reload.to_cli_hash
    rescue ActiveRecord::RecordInvalid => e
      raise ValidationError.new(e.record.errors.full_messages)
    end

    def update(type, id, attrs, actor:, agent_name: nil)
      user = resolve_user(actor)
      kind = canonical_type(type)
      record = find_record!(kind, id)
      if kind == "activity" && !record.editable_by?(user)
        message = record.system_entry? ? "This entry was written by rapport and cannot be changed" : "You can only edit activities you wrote"
        raise ValidationError.new(message)
      end
      Attributes.assign_for_update(record, kind, attrs)
      record.save!
      fresh_record(record).to_cli_hash
    rescue ActiveRecord::RecordInvalid => e
      raise ValidationError.new(e.record.errors.full_messages)
    end

    def move_deal(id, stage:, actor:, agent_name: nil)
      user = resolve_user(actor)
      deal = find_record!("deal", id)
      target = resolve_stage!(deal, stage)
      deal.move_to!(target, by: user, agent_name: agent_name)
      fresh_record(deal).to_cli_hash
    rescue ActiveRecord::RecordInvalid => e
      raise ValidationError.new(e.record.errors.full_messages)
    end

    def advance_deal(id, actor:, agent_name: nil)
      user = resolve_user(actor)
      deal = find_record!("deal", id)
      deal.advance!(by: user, agent_name: agent_name)
      fresh_record(deal).to_cli_hash
    rescue ActiveRecord::RecordInvalid => e
      raise ValidationError.new(e.record.errors.full_messages)
    end

    def win_deal(id, actor:, agent_name: nil)
      user = resolve_user(actor)
      deal = find_record!("deal", id)
      deal.win!(by: user, agent_name: agent_name)
      fresh_record(deal).to_cli_hash
    rescue ActiveRecord::RecordInvalid => e
      raise ValidationError.new(e.record.errors.full_messages)
    end

    def lose_deal(id, reason:, actor:, agent_name: nil)
      user = resolve_user(actor)
      deal = find_record!("deal", id)
      deal.lose!(reason: reason, by: user, agent_name: agent_name)
      fresh_record(deal).to_cli_hash
    rescue ActiveRecord::RecordInvalid => e
      raise ValidationError.new(e.record.errors.full_messages)
    end

    def reopen_deal(id, actor:, agent_name: nil)
      user = resolve_user(actor)
      deal = find_record!("deal", id)
      deal.reopen!(by: user, agent_name: agent_name)
      fresh_record(deal).to_cli_hash
    rescue ActiveRecord::RecordInvalid => e
      raise ValidationError.new(e.record.errors.full_messages)
    end

    def complete_task(id, actor:)
      resolve_user(actor)
      task = find_record!("task", id)
      task.complete!
      fresh_record(task).to_cli_hash
    rescue ActiveRecord::RecordInvalid => e
      raise ValidationError.new(e.record.errors.full_messages)
    end

    def log_activity(subject_type:, subject_id:, kind:, body:, actor:, agent_name: nil, occurred_at: nil)
      user = resolve_user(actor)
      subject = Attributes.find_subject!(subject_type, subject_id)
      activity = subject.activities.create!(
        kind: kind,
        body: body,
        user: user,
        agent_name: agent_name,
        occurred_at: occurred_at
      )
      activity.reload.to_cli_hash
    rescue ActiveRecord::RecordInvalid => e
      raise ValidationError.new(e.record.errors.full_messages)
    end

    def search(query, limit: DEFAULT_SEARCH_LIMIT)
      bounded = (limit.nil? ? DEFAULT_SEARCH_LIMIT : limit.to_i).clamp(1, MAX_SEARCH_LIMIT)
      Rapport::Search.ensure_built!
      Rapport::Search.query(query, limit: bounded).map(&:to_cli_hash)
    end

    def describe_fields(record_type = nil)
      types = if record_type.present?
        normalized = Attributes.normalize_subject_type(record_type)
        unless CustomField::RECORD_TYPES.include?(normalized)
          raise ValidationError.new("Unknown record type for custom fields: #{record_type}")
        end
        [ normalized ]
      else
        CustomField::RECORD_TYPES
      end

      types.index_with do |rt|
        CustomField.for_record_type(rt).active.ordered.map do |field|
          {
            key: field.key,
            label: field.label,
            field_type: field.field_type,
            options: field.options,
            required: field.required,
            group: field.group_name
          }
        end
      end
    end

    def validate_active_user!(user)
      raise UserNotFound.new("User is deactivated: #{user.email_address}") unless user.active?

      user
    end

    # Reloading the saved instance clears previous_changes before the outer
    # transaction commits. Read the response separately so events keep the diff.
    def fresh_record(record)
      record.class.find(record.id)
    end

    def find_record!(kind, id)
      parsed = Attributes.parse_id(id)
      record = parsed && list_includes(kind, MODELS.fetch(kind)).find_by(id: parsed)
      return record if record

      if parsed && %w[contact company].include?(kind)
        if (survivor = MergedRecord.survivor_for(MODELS.fetch(kind).name, parsed))
          raise Merged.new(record_type: kind, merged_id: parsed, survivor_id: survivor.id)
        end
      end

      raise NotFound.new("#{kind} ##{id} not found")
    end

    def list_scope(kind, include_all:)
      model = MODELS.fetch(kind)
      base = case kind
      when "contact", "company", "deal"
        include_all ? model.all : model.active
      when "task"
        include_all ? model.all : model.open
      else
        model.all
      end
      list_includes(kind, base)
    end

    def list_includes(kind, scope)
      case kind
      when "contact" then scope.includes(:company, :tags)
      when "company" then scope.includes(:tags)
      when "deal" then scope.includes(:contact, :stage, :tags)
      when "task" then scope.includes(:owner)
      when "activity" then scope.includes(:user)
      else scope
      end
    end

    def find_pipeline!(kind, key)
      raise ValidationError.new("A pipeline applies to deals only") unless kind == "deal"

      Pipeline.find_by(key: key.to_s.strip) || raise(NotFound.new("Pipeline '#{key}' not found"))
    end

    def apply_saved_view(kind, scope, view_key, user = nil)
      model_name = Attributes::EXTENSIBLE_MODELS[kind]
      unless model_name
        raise ValidationError.new("Saved views are only supported for contacts, companies, and deals")
      end

      key = view_key.to_s.strip.downcase
      saved_view = SavedView.visible_to(user).for_record_type(model_name).find_by(key: key)
      raise NotFound.new("Saved view '#{view_key}' not found for #{kind}") unless saved_view

      query = Rapport::Views::Query.from_view(saved_view, base_scope: scope, user: user)
      relation = query.relation
      [ relation, saved_view.sort, query.notes ]
    end

    # A stage key (or id) in the deal's own pipeline; never another pipeline's stage.
    def resolve_stage!(deal, stage)
      stage_key = stage.to_s.strip
      raise ValidationError.new("Stage is required") if stage_key.empty?

      stages = deal.pipeline.stages
      target = stages.find_by(key: stage_key)
      target ||= stages.find_by(id: Attributes.parse_id(stage_key)) if Attributes.parse_id(stage_key)
      raise NotFound.new("Stage '#{stage_key}' is not in the #{deal.pipeline.name} pipeline (#{deal.pipeline.key})") unless target

      target
    end
  end
end
