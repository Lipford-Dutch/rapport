# Emits append-only DomainEvent outbox records in after_commit for core CRM
# model mutations (Contact, Company, Deal, Task, Activity).
module EmitsDomainEvents
  extend ActiveSupport::Concern

  IGNORED_UPDATE_ATTRIBUTES = %w[updated_at last_activity_at].freeze

  included do
    after_commit :emit_domain_event_on_create, on: :create
    after_commit :emit_domain_event_on_update, on: :update
    after_commit :emit_domain_event_on_destroy, on: :destroy
  end

  private
    def domain_event_prefix
      self.class.name.downcase
    end

    def skip_domain_event?
      DomainEvent.suppressed? || (is_a?(Activity) && system_entry?)
    end

    def emit_domain_event_on_create
      return if skip_domain_event?

      DomainEvent.emit!(
        event_type: "#{domain_event_prefix}.created",
        subject_type: self.class.name,
        subject_id: id,
        payload: domain_event_snapshot,
        actor: domain_event_actor,
        agent_name: domain_event_agent_name
      )
    end

    def emit_domain_event_on_update
      return if skip_domain_event?

      changes = previous_changes.except(*IGNORED_UPDATE_ATTRIBUTES)
      return if changes.empty?

      events = resolve_update_events(changes)
      events.each do |event_type, extra_payload|
        DomainEvent.emit!(
          event_type: event_type,
          subject_type: self.class.name,
          subject_id: id,
          payload: domain_event_snapshot.merge(extra_payload.deep_stringify_keys),
          actor: domain_event_actor,
          agent_name: domain_event_agent_name
        )
      end
    end

    def emit_domain_event_on_destroy
      return if skip_domain_event?
      return unless is_a?(Activity)

      DomainEvent.emit!(
        event_type: "activity.deleted",
        subject_type: self.class.name,
        subject_id: id,
        payload: { id: id, subject_type: subject_type, subject_id: subject_id, kind: kind },
        actor: domain_event_actor,
        agent_name: domain_event_agent_name
      )
    end

    def resolve_update_events(changes)
      emitted = []
      prefix = domain_event_prefix

      if changes.key?("archived_at")
        from_val, to_val = changes["archived_at"]
        if from_val.nil? && to_val.present?
          emitted << [ "#{prefix}.archived", {} ]
        elsif from_val.present? && to_val.nil?
          emitted << [ "#{prefix}.restored", {} ]
        end
      end

      if is_a?(Deal)
        if changes.key?("status")
          from_status, to_status = changes["status"]
          case to_status
          when "won"
            emitted << [ "deal.won", { from_status: from_status } ]
          when "lost"
            emitted << [ "deal.lost", { from_status: from_status, lost_reason: lost_reason } ]
          when "open"
            emitted << [ "deal.reopened", { from_status: from_status } ] if %w[won lost].include?(from_status)
          end
        end

        if changes.key?("stage_id")
          from_id, to_id = changes["stage_id"]
          from_stage = Stage.find_by(id: from_id)
          emitted << [
            "deal.stage_changed",
            {
              from_stage_id: from_id,
              from_stage_key: from_stage&.key,
              to_stage_id: to_id,
              to_stage_key: stage&.key
            }
          ]
        end
      elsif is_a?(Task)
        if changes.key?("completed_at")
          from_val, to_val = changes["completed_at"]
          if from_val.nil? && to_val.present?
            emitted << [ "task.completed", {} ]
          elsif from_val.present? && to_val.nil?
            emitted << [ "task.reopened", {} ]
          end
        end
      end

      if emitted.empty?
        emitted << [ "#{prefix}.updated", { changed_fields: changes.keys } ]
      end

      emitted
    end

    def domain_event_snapshot
      to_cli_hash.except(:url).deep_stringify_keys
    end

    def domain_event_actor
      return Current.user if Current.user

      if is_a?(Activity)
        user
      end
    end

    def domain_event_agent_name
      Current.agent_name.presence || (is_a?(Activity) ? agent_name.presence : nil)
    end
end
