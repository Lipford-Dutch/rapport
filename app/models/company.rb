class Company < ApplicationRecord
  include Archivable
  include Trackable
  include HasCustomFields
  include Taggable
  include Searchable
  include HasFiles
  include HasPicture
  include DuplicateDetectable
  include EmitsDomainEvents
  include HasOwner

  SORT_COLUMNS = %w[name website phone owner created_at updated_at last_activity_at].freeze
  DEFAULT_SORT = "name"

  has_many :contacts, dependent: :nullify
  has_many :deals, dependent: :nullify
  has_picture :logo, resize_to_limit: [ 96, 96 ]

  normalizes :name, with: ->(v) { v.strip }
  normalizes :website, :phone, :address, :notes, :external_id, with: ->(v) { v.strip.presence }

  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  validates_length_when_changed :website, :phone, :address, :external_id, maximum: SHORT_TEXT_MAX
  validates_length_when_changed :notes, maximum: LONG_TEXT_MAX
  validates :external_id, uniqueness: true, allow_nil: true
  validates :website, format: {
    with: /\Ahttps?:\/\/[^\s]+\z/i,
    message: "must start with http:// or https://"
  }, allow_nil: true

  scope :sorted_by, ->(column, direction = "asc") {
    col = sort_column(column)
    dir = sort_direction(direction).to_sym
    if (key = custom_sort_key(col))
      order_by_custom(key, dir)
    elsif col == "owner"
      left_outer_joins(:owner).order(User.arel_table[:name].send(dir), arel_table[:id].asc)
    else
      order(arel_table[col].send(dir), id: :asc)
    end
  }

  def self.sort_column(column)
    col = column.to_s
    return col if SORT_COLUMNS.include?(col)
    return "custom:#{custom_sort_key(col)}" if custom_sort_key(col)

    DEFAULT_SORT
  end

  def self.sort_direction(direction)
    direction.to_s.downcase == "desc" ? "desc" : "asc"
  end

  def likely_duplicates
    ids = []
    if (host = self.class.website_key(website))
      pattern = "%#{self.class.sanitize_sql_like(host)}%"
      ids += self.class.where("website LIKE ? ESCAPE '\\'", pattern).pluck(:id, :website)
        .filter_map { |id, site| id if self.class.website_key(site) == host }
    end
    if (digits = self.class.phone_key(phone))
      ids += self.class.ids_matching_phone_key(digits)
    end
    scope = ids.any? ? self.class.where(id: ids.uniq) : self.class.none
    if (key = self.class.name_key(name))
      scope = scope.or(self.class.where("LOWER(TRIM(name)) = ?", key))
    end
    scope
  end

  # The company's own entries together with those on its contacts and deals,
  # newest first: what happened with this customer, wherever it was logged.
  def rolled_up_timeline
    Activity
      .where(subject: self)
      .or(Activity.where(subject_type: "Contact", subject_id: contacts.select(:id)))
      .or(Activity.where(subject_type: "Deal", subject_id: deals.select(:id)))
      .newest_first
      .includes(:user, :subject)
  end

  def search_title
    name
  end

  def search_body
    [ website, phone, address, notes, external_id, custom_and_tag_search_text ].compact_blank.join(" ")
  end

  def search_phone_numbers
    [ phone, *merged_phone_numbers, *super ]
  end

  def to_cli_hash
    {
      **Rapport::RecordLink.fields(self.class.name, id),
      id: id,
      external_id: external_id,
      name: name,
      website: website,
      phone: phone,
      address: address,
      notes: notes,
      owner_id: owner_id,
      custom: sorted_custom_values,
      tags: tag_names,
      archived_at: archived_at&.utc&.iso8601,
      created_at: created_at.utc.iso8601,
      updated_at: updated_at.utc.iso8601,
      last_activity_at: last_activity_at&.utc&.iso8601
    }
  end
end
