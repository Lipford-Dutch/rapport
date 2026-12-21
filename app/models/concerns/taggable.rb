module Taggable
  extend ActiveSupport::Concern

  included do
    has_many :taggings, as: :taggable, dependent: :destroy
    has_many :tags, through: :taggings

    validate :pending_tags_valid
    validate :pending_tags_within_length
    after_save :sync_pending_tags

    scope :tagged_with, ->(tag_name) {
      normalized = Tag.normalize_name(tag_name)
      next all if normalized.blank?

      where(id: Tagging.joins(:tag).where(taggable_type: name, tags: { name: normalized }).select(:taggable_id))
    }
  end

  def tag_names
    return @pending_tag_names if defined?(@pending_tag_names) && @pending_tag_names

    tags.map(&:name).sort
  end

  def tag_list
    tag_names.join(", ")
  end

  def tag_list=(value)
    @invalid_tag_list = false
    if value.nil? || value.is_a?(String)
      raw_items = value.to_s.split(",")
    elsif value.is_a?(Array) && value.all? { |item| item.is_a?(String) }
      raw_items = value
    else
      @invalid_tag_list = true
      @tag_list_changed = false
      return
    end

    @pending_tag_names = raw_items
      .map { |name| Tag.normalize_name(name) }
      .reject(&:blank?)
      .uniq
      .sort
    @tag_list_changed = true
  end

  def tag_list_changed?
    return false unless @tag_list_changed

    (@pending_tag_names || []) != tags.map(&:name).sort
  end

  private
    def pending_tags_valid
      errors.add(:tags, "must be an array of strings or a comma-separated string") if @invalid_tag_list
    end

    def pending_tags_within_length
      return unless @tag_list_changed

      too_long = (@pending_tag_names || []).find { |name| name.length > Tag::MAX_NAME_LENGTH }
      errors.add(:tags, "is too long (maximum is #{Tag::MAX_NAME_LENGTH} characters)") if too_long
    end

    def sync_pending_tags
      return unless @tag_list_changed

      names = @pending_tag_names || []
      existing = Tag.where(name: names).index_by(&:name)
      resolved = names.map do |name|
        existing[name] || Tag.create_or_find_by!(name: name)
      end

      self.tags = resolved
      @tag_list_changed = false
      @pending_tag_names = nil
    end
end
