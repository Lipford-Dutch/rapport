# Permanently erases a contact, company or deal. Unlike archiving (which any
# member can do and undo), erasure is owner-only, requires typing
# "DELETE <record name>", and removes the record and its own data for good.
#
# - Child records belonging to other entities are never silently destroyed:
#   erasing a contact unlinks its deals (deals.contact_id = NULL); erasing a
#   company unlinks its contacts and deals (company_id = NULL).
# - The record's own timeline entries, tasks, follow-up schedules, tags,
#   connected-app links, stage changes (for a deal) and files/picture are
#   removed inside one transaction. Active Storage blobs with no remaining
#   attachments are purged after commit so a rolled-back erase loses nothing.
# - Search entries for the record and its deleted timeline entries and tasks
#   are removed, and any unlinked contacts or deals are reindexed so search
#   no longer returns the erased name.
# - One minimal, non-PII domain event (contact.erased, company.erased or
#   deal.erased) is emitted with only record_type, id and erased_by_id.
class RecordErase
  MODELS = { "contacts" => Contact, "companies" => Company, "deals" => Deal }.freeze

  class Invalid < StandardError; end
  class Forbidden < StandardError; end

  # What the erase did, or would do.
  Result = Data.define(:record_type, :record_id, :label, :expected_confirmation, :unlinked, :deleted)

  def self.model_for(record_type)
    MODELS.fetch(record_type.to_s) { raise Invalid, "Only contacts, companies, and deals can be erased" }
  end

  def self.label_for(record)
    record.is_a?(Contact) ? record.full_name : record.name
  end

  def self.expected_confirmation(record)
    "DELETE #{label_for(record).to_s.strip}"
  end

  attr_reader :record

  def initialize(record:, by: Current.user, agent_name: Current.agent_name)
    @record = record
    @by = by
    @agent_name = agent_name.presence
  end

  def noun
    record.class.name.downcase
  end

  def expected_confirmation
    self.class.expected_confirmation(record)
  end

  def confirmation_matches?(typed)
    expected = expected_confirmation
    expected.present? && typed.to_s.strip.casecmp?(expected)
  end

  def validate_owner!
    return if @by.is_a?(User) && @by.active? && @by.owner?

    raise Forbidden, "Only workspace owners can permanently erase records"
  end

  def validate_record!
    unless MODELS.value?(record.class)
      raise Invalid, "Only contacts, companies, and deals can be erased"
    end
    raise Invalid, "Record must be saved" unless record.persisted?

    self
  end

  def validate_confirmation!(confirmation)
    return if confirmation_matches?(confirmation)

    raise Invalid, %(Type "#{expected_confirmation}" to confirm permanent erasure)
  end

  # What would happen, without changing anything.
  def preview
    validate_owner!
    validate_record!
    Result.new(
      record_type: record.class.name,
      record_id: record.id,
      label: self.class.label_for(record),
      expected_confirmation: expected_confirmation,
      unlinked: unlinked_counts,
      deleted: deleted_counts
    )
  end

  def perform!(confirmation:)
    validate_owner!
    validate_record!
    validate_confirmation!(confirmation)

    result = nil
    affected_contact_ids = []
    affected_deal_ids = []
    deleted_activity_ids = []
    deleted_task_ids = []
    blob_ids = []

    DomainEvent.suppress do
      Rapport::Search.deferring do
        ActiveRecord::Base.transaction do
          record.reload
          # Re-check against the fresh record name in case it changed before commit.
          validate_confirmation!(confirmation)
          result = preview

          affected_contact_ids = record.is_a?(Company) ? Contact.where(company_id: record.id).pluck(:id) : []
          affected_deal_ids = deal_ids_for(record)
          deleted_activity_ids = Activity.where(subject: record).pluck(:id)
          deleted_task_ids = Task.where(subject: record).pluck(:id)
          blob_ids = ActiveStorage::Attachment.where(record: record).distinct.pluck(:blob_id)

          unlink_children!
          delete_owned_associations!(deleted_activity_ids)
          record.reload.destroy!
        end
      end
    end

    purge_orphaned_blobs!(blob_ids)
    cleanup_search!(result, deleted_activity_ids, deleted_task_ids, affected_contact_ids, affected_deal_ids)
    emit_event!(result)
    result
  rescue ActiveRecord::RecordNotDestroyed => e
    raise Invalid, "Could not erase: #{e.record.errors.full_messages.to_sentence.presence || e.message}"
  rescue ActiveRecord::RecordNotFound
    raise Invalid, "Could not erase: this #{noun} no longer exists"
  end

  def unlinked_counts
    case record
    when Contact
      { deals: Deal.where(contact_id: record.id).count }
    when Company
      {
        contacts: Contact.where(company_id: record.id).count,
        deals: Deal.where(company_id: record.id).count
      }
    else
      {}
    end
  end

  def deleted_counts
    {
      activities: Activity.where(subject: record).count,
      tasks: Task.where(subject: record).count,
      schedule_runs: ScheduleRun.where(subject: record).count,
      taggings: Tagging.where(taggable: record).count,
      linked_records: LinkedRecord.where(subject: record).count,
      files: ActiveStorage::Attachment.where(record: record).count
    }
  end

  private
    def deal_ids_for(target)
      case target
      when Contact then Deal.where(contact_id: target.id).pluck(:id)
      when Company then Deal.where(company_id: target.id).pluck(:id)
      else []
      end
    end

    def unlink_children!
      case record
      when Contact
        Deal.where(contact_id: record.id).update_all(contact_id: nil)
      when Company
        Contact.where(company_id: record.id).update_all(company_id: nil)
        Deal.where(company_id: record.id).update_all(company_id: nil)
      end
    end

    def delete_owned_associations!(deleted_activity_ids)
      schedule_run_ids = ScheduleRun.where(subject: record).pluck(:id)
      Task.where(subject: record).delete_all
      if schedule_run_ids.any?
        Task.where(schedule_run_id: schedule_run_ids).update_all(schedule_run_id: nil)
        ScheduleRun.where(id: schedule_run_ids).delete_all
      end
      Activity.where(id: deleted_activity_ids).delete_all if deleted_activity_ids.any?
      Tagging.where(taggable: record).delete_all
      LinkedRecord.where(subject: record).delete_all
      DealStageChange.where(deal_id: record.id).delete_all if record.is_a?(Deal)
      ActiveStorage::Attachment.where(record: record).delete_all
    end

    def purge_orphaned_blobs!(blob_ids)
      return if blob_ids.empty?

      ActiveStorage::Blob
        .where(id: blob_ids)
        .where.not(id: ActiveStorage::Attachment.select(:blob_id))
        .find_each(&:purge)
    end

    def cleanup_search!(result, deleted_activity_ids, deleted_task_ids, affected_contact_ids, affected_deal_ids)
      Rapport::Search.remove_all(result.record_type, [ result.record_id ])
      Rapport::Search.remove_all("Activity", deleted_activity_ids)
      Rapport::Search.remove_all("Task", deleted_task_ids)

      records = []
      if affected_contact_ids.any?
        records.concat(Contact.where(id: affected_contact_ids).includes(:company, :tags).to_a)
      end
      if affected_deal_ids.any?
        records.concat(Deal.where(id: affected_deal_ids).includes(:contact, :company, :stage, :tags).to_a)
      end
      Rapport::Search.index_all(records) if records.any?
    end

    # Minimal non-PII audit event: never copy erased fields into the event payload.
    def emit_event!(result)
      DomainEvent.emit!(
        event_type: "#{result.record_type.downcase}.erased",
        subject_type: result.record_type,
        subject_id: result.record_id,
        payload: {
          "id" => result.record_id,
          "record_type" => result.record_type,
          "erased_by_id" => @by.id
        },
        actor: @by,
        agent_name: @agent_name
      )
    end
end
