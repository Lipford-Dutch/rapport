class SavedView < ApplicationRecord
  RECORD_TYPES = %w[Contact Company Deal].freeze
  KEY_FORMAT = /\A[a-z][a-z0-9_-]*\z/
  OPS = %w[eq not_eq contains gt lt is_empty is_present].freeze
  VALUELESS_OPS = %w[is_empty is_present].freeze
  DIRECTIONS = %w[asc desc].freeze

  belongs_to :created_by, class_name: "User", optional: true

  normalizes :key, with: ->(v) { v.to_s.strip.downcase }
  normalizes :name, with: ->(v) { v.to_s.strip }
  normalizes :pack_name, with: ->(v) { v.to_s.strip.downcase.presence }
  normalizes :group_by, with: ->(v) { v.to_s.strip.sub(/\Acustom:/, "custom.").presence }

  before_validation :assign_key_from_name, on: :create
  before_validation :normalize_structured_fields
  before_create :assign_default_position
  before_update :bump_version_if_changed

  validates :created_by, presence: true, unless: :shared?
  validates :record_type, inclusion: { in: RECORD_TYPES }
  validates :key, presence: true, format: { with: KEY_FORMAT }, uniqueness: { scope: :record_type }
  validates_length_when_changed :key, maximum: SHORT_TEXT_MAX
  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  validates_length_when_changed :pack_name, maximum: SHORT_TEXT_MAX
  validates :version, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validate :filters_are_valid
  validate :sort_is_valid
  validate :columns_are_valid
  validate :group_by_is_valid, if: -> { group_by.present? && (new_record? || will_save_change_to_group_by?) }

  scope :for_record_type, ->(type) { where(record_type: type.to_s) }
  scope :visible_to, ->(member) {
    team = where(shared: true)
    member&.id ? team.or(where(created_by_id: member.id)) : team
  }
  scope :ordered, -> { order(:position, :id) }

  def from_pack?
    pack_name.present?
  end

  def manageable_by?(member)
    member.present? && ((created_by_id.present? && created_by_id == member.id) || (shared? && member.owner?))
  end

  def sort_field
    sort.is_a?(Hash) ? sort["field"].presence : nil
  end

  def sort_direction
    sort.is_a?(Hash) ? sort["direction"].presence : nil
  end

  def filter_list
    Array(filters).select { |f| f.is_a?(Hash) }
  end

  def column_list
    Array(columns).map(&:to_s).reject(&:blank?)
  end

  def grouping
    Rapport::Views::Grouping.for(record_type, group_by)
  end

  # A copy with a fresh key and name, not tied to any pack.
  def duplicate
    self.class.new(
      record_type: record_type,
      name: "#{name} (copy)".first(SHORT_TEXT_MAX),
      filters: filter_list.map(&:dup),
      sort: sort.is_a?(Hash) ? sort.dup : {},
      columns: column_list.dup,
      group_by: group_by
    )
  end

  def custom_column_keys
    column_list.filter_map { |c| c.delete_prefix("custom:") if c.start_with?("custom:") } +
      column_list.filter_map { |c| c.delete_prefix("custom.") if c.start_with?("custom.") }
  end

  private
    def assign_key_from_name
      return if key.present? || name.blank?

      base = name.downcase.gsub(/[^a-z0-9]+/, "_").gsub(/\A_+|_+\z/, "").first(180)
      base = "view" if base.blank? || !base.match?(/\A[a-z]/)
      candidate = base
      n = 2
      while self.class.exists?(record_type: record_type, key: candidate)
        candidate = "#{base}_#{n}"
        n += 1
      end
      self.key = candidate
    end

    def normalize_structured_fields
      self.filters = Array(filters).filter_map do |item|
        next unless item.is_a?(Hash)

        h = item.stringify_keys
        field = h["field"].to_s.strip
        op = h["op"].to_s.strip
        next if field.blank?

        entry = { "field" => field, "op" => op }
        entry["value"] = h["value"].to_s.strip unless VALUELESS_OPS.include?(op)
        entry
      end

      if sort.is_a?(Hash) && sort.stringify_keys["field"].present?
        h = sort.stringify_keys
        self.sort = {
          "field" => h["field"].to_s.strip,
          "direction" => h["direction"].to_s.strip.downcase.presence || "asc"
        }
      else
        self.sort = {}
      end

      self.columns = Array(columns).map { |c| c.to_s.strip }.reject(&:blank?).uniq
    end

    def assign_default_position
      siblings = self.class.for_record_type(record_type)
      if position.nil? || (position.zero? && siblings.exists?)
        self.position = (siblings.maximum(:position) || -1) + 1
      end
    end

    def bump_version_if_changed
      watched = %w[shared name filters sort columns group_by position]
      self.version = version.to_i + 1 if (changed & watched).any?
    end

    def filters_are_valid
      unless filters.is_a?(Array)
        errors.add(:filters, "must be a list")
        return
      end

      filters.each_with_index do |filter, idx|
        field = filter["field"]
        op = filter["op"]
        unless Rapport::Views::Query.valid_filter_field?(record_type, field)
          errors.add(:filters, "entry #{idx + 1} has unknown field #{field.inspect}")
        end
        unless OPS.include?(op)
          errors.add(:filters, "entry #{idx + 1} has unknown op #{op.inspect}")
        end
        if OPS.include?(op) && !VALUELESS_OPS.include?(op) && filter["value"].blank?
          errors.add(:filters, "entry #{idx + 1} requires a value for #{op}")
        end
        if (token_error = Rapport::Views::Tokens.error(record_type, field, op, filter["value"]))
          errors.add(:filters, "entry #{idx + 1}: #{token_error}")
        elsif OPS.include?(op) && !VALUELESS_OPS.include?(op) && filter["value"].present? &&
              !Rapport::Views::Tokens.me?(filter["value"]) && !Rapport::Views::Tokens.today?(filter["value"])
          if (value_error = Rapport::Views::FilterValues.value_problem(record_type, field, op, filter["value"]))
            errors.add(:filters, "entry #{idx + 1}: #{value_error}")
          end
        end
      end
    end

    def sort_is_valid
      return if sort.blank?

      unless sort.is_a?(Hash)
        errors.add(:sort, "must be a mapping")
        return
      end

      field = sort["field"]
      dir = sort["direction"]
      unless Rapport::Views::Query.valid_sort_field?(record_type, field)
        errors.add(:sort, "has unknown field #{field.inspect}")
      end
      unless DIRECTIONS.include?(dir)
        errors.add(:sort, "direction must be asc or desc")
      end
    end

    def group_by_is_valid
      return if Rapport::Views::Grouping.valid?(record_type, group_by)

      errors.add(:group_by, "has unknown field #{group_by.inspect}")
    end

    def columns_are_valid
      unless columns.is_a?(Array)
        errors.add(:columns, "must be a list")
        return
      end

      columns.each do |col|
        unless Rapport::Views::Query.valid_column?(record_type, col)
          errors.add(:columns, "has unknown column #{col.inspect}")
        end
      end
    end
end
