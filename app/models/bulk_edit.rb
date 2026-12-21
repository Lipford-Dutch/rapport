# One change applied to many contacts, companies or deals at once, picked from
# a list: add or remove a tag, archive or restore, hand them to another owner,
# and for deals move them to another stage.
#
# Each record is changed on its own, through the same model methods a single
# edit uses, so every rule still holds (a closed or archived deal keeps its
# stage, a stage must belong to the deal's pipeline). A record a rule refuses
# is skipped with the reason; the others are still changed.
class BulkEdit
  MAX_RECORDS = 200

  MODELS = { "contacts" => Contact, "companies" => Company, "deals" => Deal }.freeze

  # What each record's save and search entry read, loaded once for them all.
  PRELOADS = {
    "contacts" => %i[tags company],
    "companies" => %i[tags],
    "deals" => %i[tags contact company pipeline stage]
  }.freeze

  COMMON_ACTIONS = %w[add_tag remove_tag archive restore].freeze
  ACTIONS = {
    "contacts" => COMMON_ACTIONS + %w[change_owner],
    "companies" => COMMON_ACTIONS + %w[change_owner],
    "deals" => COMMON_ACTIONS + %w[change_owner move_stage]
  }.freeze

  class Invalid < StandardError; end

  # updated: records changed; unchanged: records that already matched;
  # skipped: [record, reason] pairs a rule refused.
  Result = Data.define(:noun, :action, :updated, :unchanged, :skipped) do
    def summary
      parts = []
      parts << "#{noun_count(updated.size)} #{verb}" if updated.any? || (unchanged.empty? && skipped.empty?)
      parts << "#{noun_count(unchanged.size)} already #{state}" if unchanged.any?
      parts << "#{noun_count(skipped.size)} skipped" if skipped.any?
      "#{parts.join("; ")}."
    end

    def skipped_details
      skipped.map { |record, reason| "#{BulkEdit.label_for(record)}: #{reason}" }
    end

    private
      def noun_count(count)
        "#{count} #{count == 1 ? noun.singularize : noun}"
      end

      def verb
        { "add_tag" => "tagged", "remove_tag" => "untagged", "archive" => "archived", "restore" => "restored",
          "change_owner" => "reassigned", "move_stage" => "moved" }.fetch(action)
      end

      def state
        { "add_tag" => "tagged", "remove_tag" => "without the tag", "archive" => "archived", "restore" => "active",
          "change_owner" => "with that owner", "move_stage" => "in that stage" }.fetch(action)
      end
  end

  def self.label_for(record)
    case record
    when Contact then record.full_name
    else record.name
    end
  end

  attr_reader :record_type, :action

  # record_type: "contacts", "companies" or "deals"; ids: the picked records;
  # tag, owner_id, stage_id: what the action needs.
  def initialize(record_type:, ids:, action:, by: Current.user, tag: nil, owner_id: nil, stage_id: nil)
    @record_type = record_type.to_s
    @ids = Array(ids).map(&:to_s).reject(&:blank?).uniq
    @action = action.to_s
    @by = by
    @tag = tag
    @owner_id = owner_id
    @stage_id = stage_id
  end

  def perform
    validate!
    updated = []
    unchanged = []
    skipped = []

    # Each save would write its own search entry; they are written together after.
    Rapport::Search.deferring do
      records.each do |record|
        outcome = apply(record)
        (outcome == :unchanged ? unchanged : updated) << record
      rescue ActiveRecord::RecordInvalid => e
        record.restore_attributes if record.respond_to?(:restore_attributes)
        skipped << [ record, e.record.errors.full_messages.to_sentence.presence || "could not be saved" ]
      end
    end
    Rapport::Search.index_all(updated) if updated.any?

    Result.new(noun: record_type, action: action, updated: updated, unchanged: unchanged, skipped: skipped)
  end

  private
    def model
      MODELS.fetch(record_type)
    end

    def validate!
      raise Invalid, "Unknown record type." unless MODELS.key?(record_type)
      raise Invalid, "Choose what to do with the selected #{record_type}." unless ACTIONS.fetch(record_type).include?(action)
      raise Invalid, "Select at least one #{record_type.singularize}." if @ids.empty?
      raise Invalid, "Select at most #{MAX_RECORDS} #{record_type} at a time." if @ids.size > MAX_RECORDS

      case action
      when "add_tag", "remove_tag"
        raise Invalid, "Enter a tag." if tag_names.empty?
        if tag_names.any? { |name| name.length > Tag::MAX_NAME_LENGTH }
          raise Invalid, "Tags are at most #{Tag::MAX_NAME_LENGTH} characters."
        end
      when "change_owner"
        raise Invalid, "Choose an active member as the owner." unless new_owner
      when "move_stage"
        raise Invalid, "Choose a stage." unless new_stage
      end
    end

    def records
      found = model.where(id: @ids).includes(*PRELOADS.fetch(record_type)).order(:id).to_a
      raise Invalid, "None of the selected #{record_type} were found." if found.empty?

      found
    end

    # Accepts a comma-separated string or an array of tag strings.
    def tag_names
      @tag_names ||= begin
        raw_items = case @tag
        when Array
          @tag.flat_map { |item| item.is_a?(String) ? item.split(",") : raise(Invalid, "Tags must be strings.") }
        when String, nil
          @tag.to_s.split(",")
        else
          raise Invalid, "Tags must be strings."
        end
        raw_items.map { |name| Tag.normalize_name(name) }.reject(&:blank?).uniq
      end
    end

    def new_owner
      return @new_owner if defined?(@new_owner)

      @new_owner = User.active.find_by(id: @owner_id.presence)
    end

    def new_stage
      return @new_stage if defined?(@new_stage)

      @new_stage = Stage.find_by(id: @stage_id.presence)
    end

    def apply(record)
      case action
      when "add_tag" then change_tags(record) { |names| names | tag_names }
      when "remove_tag" then change_tags(record) { |names| names - tag_names }
      when "archive" then change_archive(record, archive: true)
      when "restore" then change_archive(record, archive: false)
      when "change_owner" then change_owner(record)
      when "move_stage" then move_stage(record)
      end
    end

    def change_tags(record)
      names = record.tag_names
      wanted = yield(names)
      return :unchanged if wanted.sort == names.sort

      record.tag_list = wanted
      record.save!
      :updated
    end

    def change_archive(record, archive:)
      return :unchanged if record.archived? == archive

      archive ? record.archive! : record.restore!
      :updated
    end

    def change_owner(record)
      return :unchanged if record.owner_id == new_owner.id

      record.update!(owner: new_owner)
      :updated
    end

    def move_stage(record)
      return :unchanged if record.stage_id == new_stage.id

      record.move_to!(new_stage, by: @by)
      :updated
    end
end
