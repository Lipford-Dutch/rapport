module Taggable
  extend ActiveSupport::Concern

  included do
    has_many :taggings, as: :taggable, dependent: :destroy
    has_many :tags, through: :taggings

    after_save :sync_pending_tags

    scope :tagged_with, ->(tag_name) {
      normalized = Tag.normalize_name(tag_name)
      next all if normalized.blank?

      joins(:tags).where(tags: { name: normalized }).distinct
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
    raw_items = value.is_a?(Array) ? value : value.to_s.split(",")
    @pending_tag_names = raw_items
      .map { |name| Tag.normalize_name(name) }
      .reject(&:blank?)
      .uniq
      .sort
    @tag_list_changed = true
  end

  private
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
