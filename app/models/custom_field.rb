class CustomField < ApplicationRecord
  RECORD_TYPES = %w[Contact Company Deal].freeze
  FIELD_TYPES = %w[text number date select].freeze
  KEY_FORMAT = /\A[a-z][a-z0-9_]*\z/

  normalizes :key, with: ->(v) { v.to_s.strip.downcase }
  normalizes :label, with: ->(v) { v.to_s.strip }
  normalizes :group_name, with: ->(v) { v.to_s.strip.presence }

  before_validation :normalize_options
  before_create :assign_default_position

  validates :record_type, inclusion: { in: RECORD_TYPES }
  validates :key,
    presence: true,
    format: { with: KEY_FORMAT, message: "must use lowercase letters, numbers, and underscores, starting with a letter" },
    uniqueness: { scope: :record_type }
  validates :label, presence: true
  validates :field_type, inclusion: { in: FIELD_TYPES }
  validate :key_is_immutable, on: :update
  validate :options_valid_for_field_type

  scope :for_record_type, ->(type) { where(record_type: type.to_s) }
  scope :active, -> { where(retired_at: nil) }
  scope :retired, -> { where.not(retired_at: nil) }
  scope :ordered, -> { order(:position, :id) }

  def self.valid_record_type(type)
    RECORD_TYPES.include?(type.to_s) ? type.to_s : RECORD_TYPES.first
  end

  def self.grouped_active_for(record_type)
    fields = for_record_type(record_type).active.ordered.to_a
    ungrouped, grouped = fields.partition { |f| f.group_name.blank? }

    sections = []
    sections << [ nil, ungrouped ] if ungrouped.any?
    grouped.group_by(&:group_name).each { |name, list| sections << [ name, list ] }
    sections
  end

  def active?
    retired_at.nil?
  end

  def retired?
    retired_at.present?
  end

  def retire!
    update!(retired_at: Time.current)
  end

  def restore!
    update!(retired_at: nil)
  end

  def options_text
    Array(options).join("\n")
  end

  def options_text=(text)
    self.options = text.to_s.split(/\r?\n/).map(&:strip).reject(&:blank?).uniq
  end

  def move_up!
    reorder_by(-1)
  end

  def move_down!
    reorder_by(1)
  end

  private
    def normalize_options
      if field_type == "select"
        self.options = Array(options).map { |o| o.to_s.strip }.reject(&:blank?).uniq
      else
        self.options = []
      end
    end

    def assign_default_position
      siblings = self.class.for_record_type(record_type)
      if position.nil? || (position.zero? && siblings.exists?)
        self.position = (siblings.maximum(:position) || -1) + 1
      end
    end

    def key_is_immutable
      errors.add(:key, "cannot be changed once created") if will_save_change_to_key?
    end

    def options_valid_for_field_type
      return unless field_type == "select"

      errors.add(:options, "must include at least one choice") if Array(options).empty?
    end

    def reorder_by(delta)
      transaction do
        ordered_fields = self.class.for_record_type(record_type).ordered.to_a
        index = ordered_fields.index { |f| f.id == id }
        return unless index

        target = index + delta
        return if target.negative? || target >= ordered_fields.length

        ordered_fields[index], ordered_fields[target] = ordered_fields[target], ordered_fields[index]
        ordered_fields.each_with_index do |field, pos|
          field.update_column(:position, pos) if field.position != pos
        end
      end
    end
end
