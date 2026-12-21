# Folds one contact or company (the duplicate) into another of the same kind
# (the survivor), so nothing that was on the duplicate is lost:
#
# - Fields: the survivor keeps every value it has; a blank one is filled from
#   the duplicate. A duplicate value the survivor already differs on (another
#   email, phone, name or custom value) and the duplicate's notes are written
#   under a dated "Merged from" heading at the end of the survivor's notes,
#   so they stay readable and searchable.
# - Everything attached moves to the survivor: deals, timeline entries, tasks,
#   follow-up schedules, files and, for a company, its contacts. Tags are
#   combined. A picture moves when the survivor has none, and is kept as a
#   file when it has one.
# - The duplicate is then deleted. Its search entry goes with it, and the
#   survivor and every record that moved to it are indexed again, as a
#   rebuild would index them.
# - The survivor's timeline gets a system entry naming the duplicate, and one
#   contact.merged or company.merged event is emitted (per-record events for
#   the moves are not).
#
# All of it happens in one transaction: if any step fails nothing has moved.
class RecordMerge
  MODELS = { "contacts" => Contact, "companies" => Company }.freeze

  class Invalid < StandardError; end

  # One row of the field plan. outcome is :same (equal or both blank), :keep
  # (only the survivor has one), :fill (the survivor's blank is filled) or
  # :note (both differ: the duplicate's goes into the notes).
  Field = Data.define(:key, :label, :survivor_value, :duplicate_value, :outcome)

  # One duplicate schedule run that will be stopped because the survivor already runs it.
  StoppedSchedule = Data.define(:schedule_name, :open_tasks)

  # What the merge did, or would do.
  Result = Data.define(:survivor, :duplicate_label, :duplicate_id, :fields, :counts, :tags_added, :merged_notes, :stopped_schedules)

  # Record attributes compared field by field (name and notes apart).
  ATTRIBUTES = {
    Contact => { "email" => "Email", "phone" => "Phone", "title" => "Title", "company_id" => "Company", "owner_id" => "Owner", "external_id" => "External ID" },
    Company => { "website" => "Website", "phone" => "Phone", "address" => "Address", "owner_id" => "Owner", "external_id" => "External ID" }
  }.freeze

  def self.model_for(record_type)
    MODELS.fetch(record_type.to_s) { raise Invalid, "Only contacts and companies can be merged" }
  end

  def self.label_for(record)
    record.is_a?(Contact) ? record.full_name : record.name
  end

  attr_reader :survivor, :duplicate

  def initialize(survivor:, duplicate:, by: Current.user, agent_name: Current.agent_name)
    @survivor = survivor
    @duplicate = duplicate
    @by = by
    @agent_name = agent_name.presence
  end

  def noun
    survivor.is_a?(Contact) ? "contact" : "company"
  end

  def validate!
    unless MODELS.value?(survivor.class) && MODELS.value?(duplicate.class)
      raise Invalid, "Only contacts and companies can be merged"
    end
    raise Invalid, "A #{noun} can only be merged into another #{noun}" unless survivor.class == duplicate.class
    raise Invalid, "Both records must be saved" unless survivor.persisted? && duplicate.persisted?
    raise Invalid, "A #{noun} cannot be merged into itself" if survivor.id == duplicate.id

    self
  end

  # What would happen, without changing anything.
  def preview
    validate!
    plan = field_plan
    notes_block = merged_notes_block(plan)
    validate_notes_length!(notes_block)
    Result.new(
      survivor: survivor, duplicate_label: self.class.label_for(duplicate), duplicate_id: duplicate.id,
      fields: plan, counts: counts, tags_added: duplicate.tag_names - survivor.tag_names,
      merged_notes: notes_block, stopped_schedules: stopped_schedules_plan
    )
  end

  def perform!
    validate!
    result = nil
    DomainEvent.suppress do
      Rapport::Search.deferring do
        ActiveRecord::Base.transaction do
          survivor.reload
          duplicate.reload
          result = preview
          @duplicate_snapshot = duplicate.to_cli_hash.except(:url).deep_stringify_keys
          move_children!
          merge_fields!(result)
          destroy_duplicate!
          log_entry!(result)
        end
      end
    end
    reindex!
    emit_event!(result)
    result
  rescue ActiveRecord::RecordInvalid => e
    raise Invalid, "Could not merge: #{e.record.errors.full_messages.to_sentence}"
  rescue ActiveRecord::RecordNotDestroyed => e
    raise Invalid, "Could not merge: #{e.record.errors.full_messages.to_sentence.presence || e.message}"
  rescue ActiveRecord::RecordNotFound
    raise Invalid, "Could not merge: one of the two #{noun.pluralize} no longer exists"
  end

  # How many of each kind of record will move.
  def counts
    overlapping_ids = overlapping_schedule_runs.map(&:id)
    removed_task_ids = overlapping_ids.any? ? Task.open.where(schedule_run_id: overlapping_ids).pluck(:id) : []
    {
      deals: deals_of(duplicate).count,
      contacts: survivor.is_a?(Company) ? Contact.where(company_id: duplicate.id).count : 0,
      activities: Activity.where(subject: duplicate).count,
      tasks: Task.where(subject: duplicate).where.not(id: removed_task_ids).count,
      schedule_runs: ScheduleRun.where(subject: duplicate).where.not(id: overlapping_ids).count,
      files: ActiveStorage::Attachment.where(record: duplicate).count
    }
  end

  def field_plan
    plan = [ name_field ]
    ATTRIBUTES.fetch(survivor.class).each do |key, label|
      plan << compare(key, label, display(key, survivor.public_send(key)), display(key, duplicate.public_send(key)))
    end
    custom_keys.each do |key|
      plan << compare_custom(key)
    end
    plan
  end

  private
    def deals_of(record)
      record.is_a?(Contact) ? Deal.where(contact_id: record.id) : Deal.where(company_id: record.id)
    end

    def name_field
      s = self.class.label_for(survivor)
      d = self.class.label_for(duplicate)
      outcome =
        if s.casecmp?(d) then :same
        elsif survivor.is_a?(Contact) && survivor.last_name.blank? && duplicate.last_name.present? &&
              survivor.first_name.casecmp?(duplicate.first_name) then :fill
        else :note
        end
      Field.new(key: "name", label: "Name", survivor_value: s, duplicate_value: d, outcome: outcome)
    end

    def compare(key, label, s, d)
      outcome =
        if s.to_s == d.to_s then :same
        elsif d.blank? then :keep
        elsif s.blank? && fillable?(key) then :fill
        else :note
        end
      Field.new(key: key, label: label, survivor_value: s, duplicate_value: d, outcome: outcome)
    end

    # A deactivated member cannot be made owner, so their name goes to the notes.
    def fillable?(key)
      key != "owner_id" || duplicate.owner.nil? || duplicate.owner.active?
    end

    def display(key, value)
      return Company.find_by(id: value)&.name || (value && "##{value}") if key == "company_id"
      return User.find_by(id: value)&.name || (value && "##{value}") if key == "owner_id"

      value
    end

    def custom_keys
      (survivor.custom_values_hash.keys | duplicate.custom_values_hash.keys).sort
    end

    def custom_label(key)
      CustomField.find_cached(survivor.class.name, key)&.label || key
    end

    def custom_display(record, key)
      raw = record.raw_custom_value(key)
      return nil if raw.nil? || (raw.respond_to?(:empty?) && raw.empty?) || raw.to_s.strip.empty?

      field = CustomField.find_cached(record.class.name, key)
      case field&.field_type
      when "date"
        parsed = raw.is_a?(Date) ? raw : Date.iso8601(raw.to_s)
        parsed.strftime("%b %-d, %Y")
      when "checkbox"
        value = record.custom_value(key, field: field)
        value == true ? "Yes" : (value == false ? "No" : raw.to_s)
      when "currency"
        value = record.custom_value(key, field: field)
        value.is_a?(Numeric) ? Rapport::Money.format(value) : raw.to_s
      else
        raw.is_a?(Array) ? raw.join(", ") : raw.to_s
      end
    rescue Date::Error
      raw.to_s
    end

    def compare_custom(key)
      s = custom_display(survivor, key)
      d = custom_display(duplicate, key)
      field = compare("custom.#{key}", custom_label(key), s, d)
      if field.outcome == :fill && !custom_value_accepted_by_survivor?(key, duplicate.raw_custom_value(key))
        Field.new(key: field.key, label: field.label, survivor_value: s, duplicate_value: d, outcome: :note)
      else
        field
      end
    end

    def custom_value_accepted_by_survivor?(key, raw_value)
      return true unless survivor.class.active_custom_field(key)

      probe = survivor.class.new(custom_values: { key => raw_value })
      probe.valid?
      probe.errors[:"custom_#{key}"].empty?
    end

    def overlapping_schedule_runs
      survivor_schedule_ids = ScheduleRun.running.where(subject: survivor).pluck(:task_schedule_id).uniq
      return [] if survivor_schedule_ids.empty?

      ScheduleRun.running
        .where(subject: duplicate, task_schedule_id: survivor_schedule_ids)
        .includes(:task_schedule)
        .order(:created_at, :id)
        .to_a
    end

    def stopped_schedules_plan
      overlapping_schedule_runs.map do |run|
        StoppedSchedule.new(schedule_name: run.task_schedule.name, open_tasks: run.tasks.open.count)
      end
    end

    def merged_notes_block(plan = field_plan)
      lines = plan.select { |f| f.outcome == :note }.map { |f| "#{f.label}: #{f.duplicate_value}" }
      own = duplicate.notes.to_s.strip
      lines << own if own.present? && !survivor.notes.to_s.include?(own)
      return nil if lines.empty?

      heading = "--- Merged from #{noun} ##{duplicate.id}, #{self.class.label_for(duplicate)} (#{Time.zone.today.iso8601}) ---"
      [ heading, *lines ].join("\n")
    end

    def validate_notes_length!(notes_block)
      return unless notes_block

      combined = [ survivor.notes.presence, notes_block ].compact.join("\n\n")
      return if combined.length <= ApplicationRecord::LONG_TEXT_MAX

      raise Invalid, "Merged notes would be #{combined.length} characters, over the #{ApplicationRecord::LONG_TEXT_MAX}-character limit. Shorten the notes on one of the #{noun.pluralize} before merging."
    end

    def move_children!
      to = survivor.id
      if survivor.is_a?(Contact)
        Deal.where(contact_id: duplicate.id).update_all(contact_id: to)
      else
        Deal.where(company_id: duplicate.id).update_all(company_id: to)
        Contact.where(company_id: duplicate.id).update_all(company_id: to)
      end

      stop_overlapping_schedules!
      unpin_over_cap!
      Activity.where(subject: duplicate).update_all(subject_id: to)
      # Search indexes only task titles and reads the current subject at query time.
      Task.where(subject: duplicate).update_all(subject_id: to)
      ScheduleRun.where(subject: duplicate).update_all(subject_id: to)
      move_taggings!
      move_files!
      move_links!
    end

    def stop_overlapping_schedules!
      @removed_task_ids = []
      overlapping_schedule_runs.each do |run|
        open_ids = run.tasks.open.pluck(:id)
        if open_ids.any?
          Task.where(id: open_ids).delete_all
          @removed_task_ids.concat(open_ids)
        end
        run.update_columns(stopped_at: Time.current)
      end
    end

    # A company's links to records in connected apps move with it; one the
    # survivor already has is dropped rather than doubled.
    def move_links!
      LinkedRecord.where(subject: duplicate).find_each do |link|
        if LinkedRecord.exists?(link_connection_id: link.link_connection_id, subject: survivor,
            remote_type: link.remote_type, remote_id: link.remote_id)
          link.delete
        else
          link.update_columns(subject_id: survivor.id)
        end
      end
    end

    # A record shows at most Activity::MAX_PINNED pinned entries: the
    # survivor's own stay pinned, and the duplicate's newest fill what is left.
    def unpin_over_cap!
      room = [ Activity::MAX_PINNED - Activity.where(subject: survivor).where.not(pinned_at: nil).count, 0 ].max
      pinned = Activity.where(subject: duplicate).pinned.pluck(:id)
      Activity.where(id: pinned.drop(room)).update_all(pinned_at: nil)
    end

    def move_taggings!
      held = Tagging.where(taggable: survivor).pluck(:tag_id)
      Tagging.where(taggable: duplicate, tag_id: held).delete_all
      Tagging.where(taggable: duplicate).update_all(taggable_id: survivor.id)
    end

    def move_files!
      survivor_blobs = ActiveStorage::Attachment.where(record: survivor, name: "files").pluck(:blob_id)
      ActiveStorage::Attachment.where(record: duplicate, name: "files", blob_id: survivor_blobs).delete_all
      ActiveStorage::Attachment.where(record: duplicate, name: "files").update_all(record_id: survivor.id)

      picture = ActiveStorage::Attachment.find_by(record: duplicate, name: survivor.picture_name.to_s)
      return unless picture

      if ActiveStorage::Attachment.where(record: survivor, name: survivor.picture_name.to_s).exists?
        # The survivor keeps its own picture; the duplicate's is kept as a file.
        if survivor_blobs.include?(picture.blob_id)
          picture.delete
        else
          picture.update_columns(record_id: survivor.id, name: "files")
        end
      else
        picture.update_columns(record_id: survivor.id)
      end
    end

    def merge_fields!(result)
      fills = result.fields.select { |f| f.outcome == :fill && !f.key.start_with?("custom.") }
      values = fills.to_h do |field|
        field.key == "name" ? [ "last_name", duplicate.last_name ] : [ field.key, duplicate.public_send(field.key) ]
      end

      # The external ID is unique, so the duplicate lets go of it first.
      duplicate.update_columns(external_id: nil) if values.key?("external_id")
      values.each { |key, value| survivor.public_send(:"#{key}=", value) }

      custom = survivor.custom_values_hash.dup
      result.fields.each do |field|
        next unless field.outcome == :fill && field.key.start_with?("custom.")

        key = field.key.delete_prefix("custom.")
        custom[key] = duplicate.raw_custom_value(key)
      end
      survivor.custom_values = custom

      notes_block = result.merged_notes
      survivor.notes = [ survivor.notes.presence, notes_block ].compact.join("\n\n") if notes_block
      survivor.save!
      # Both timelines are now the survivor's, so its newest member-written
      # entry is the later of the two records' last activity.
      survivor.refresh_last_activity!
    end

    def destroy_duplicate!
      MergedRecord.record_merge!(record_type: survivor.class.name, merged_id: duplicate.id, survivor_id: survivor.id)
      # Drop cached associations so destroy sees that nothing is left on it.
      duplicate.reload.destroy!
    end

    def log_entry!(result)
      moved = result.counts.filter_map do |kind, count|
        next if count.zero?

        noun = { deals: "deal", contacts: "contact", activities: "timeline entry", tasks: "task",
                 schedule_runs: "schedule", files: "file" }.fetch(kind)
        ActionController::Base.helpers.pluralize(count, noun, plural: noun == "timeline entry" ? "timeline entries" : nil)
      end
      body = +"Merged #{result.duplicate_label} (#{noun} ##{result.duplicate_id}) into this #{noun}"
      body << ": moved #{moved.to_sentence}" if moved.any?
      body << (moved.any? ? "; " : ": ") + "added #{ActionController::Base.helpers.pluralize(result.tags_added.size, 'tag')}" if result.tags_added.any?
      body << "."
      survivor.activities.create!(
        kind: "note", body: body, user: @by, agent_name: @agent_name, system_entry: true, occurred_at: Time.current
      )
    end

    def reindex!
      Rapport::Search.remove_all("Task", @removed_task_ids) if @removed_task_ids&.any?
      survivor.reload
      records = [ survivor ]
      records.concat(deals_of(survivor).includes(:contact, :company, :stage, :tags).to_a)
      records.concat(Contact.where(company_id: survivor.id).includes(:company, :tags).to_a) if survivor.is_a?(Company)
      Rapport::Search.index_all(records)
    end

    def emit_event!(result)
      DomainEvent.emit!(
        event_type: "#{noun}.merged",
        subject_type: survivor.class.name,
        subject_id: survivor.id,
        payload: survivor.to_cli_hash.except(:url).deep_stringify_keys.merge(
          "merged" => @duplicate_snapshot || { "id" => result.duplicate_id },
          "moved" => result.counts.stringify_keys,
          "tags_added" => result.tags_added
        ),
        actor: @by,
        agent_name: @agent_name
      )
    end
end
