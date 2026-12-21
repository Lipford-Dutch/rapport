class Contact < ApplicationRecord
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

  SORT_COLUMNS = %w[name email phone title company owner created_at updated_at last_activity_at].freeze
  DEFAULT_SORT = "name"

  belongs_to :company, optional: true
  has_many :deals, dependent: :restrict_with_error
  has_picture :avatar, resize_to_fill: [ 96, 96 ]

  normalizes :first_name, with: ->(v) { v.strip }
  normalizes :last_name, :phone, :title, :notes, :external_id, with: ->(v) { v.strip.presence }
  normalizes :email, with: ->(v) { v.strip.downcase.presence }

  validates :first_name, presence: true
  validates_length_when_changed :first_name, maximum: SHORT_TEXT_MAX
  validates_length_when_changed :last_name, :email, :phone, :title, :external_id, maximum: SHORT_TEXT_MAX
  validates_length_when_changed :notes, maximum: LONG_TEXT_MAX
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_nil: true
  validates :external_id, uniqueness: true, allow_nil: true
  validate :company_must_exist, if: -> { company_id.present? }

  scope :sorted_by, ->(column, direction = "asc") {
    col = sort_column(column)
    dir = sort_direction(direction).to_sym
    if (key = custom_sort_key(col))
      order_by_custom(key, dir)
    else
      case col
      when "name"
        order(arel_table[:last_name].send(dir), arel_table[:first_name].send(dir), id: :asc)
      when "company"
        left_outer_joins(:company).order(Company.arel_table[:name].send(dir), arel_table[:id].asc)
      when "owner"
        left_outer_joins(:owner).order(User.arel_table[:name].send(dir), arel_table[:id].asc)
      else
        order(arel_table[col].send(dir), id: :asc)
      end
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
    scope = self.class.none
    if (key = self.class.email_key(email))
      scope = scope.or(self.class.where(email: key))
    end
    if (digits = self.class.phone_key(phone))
      ids = self.class.ids_matching_phone_key(digits)
      scope = scope.or(self.class.where(id: ids)) if ids.any?
    end
    scope
  end

  def full_name
    [ first_name, last_name ].compact_blank.join(" ")
  end

  def search_title
    full_name
  end

  def search_body
    [ email, phone, title, company&.name, notes, external_id, custom_and_tag_search_text ].compact_blank.join(" ")
  end

  def search_phone_numbers
    [ phone, *merged_phone_numbers, *super ]
  end

  def to_cli_hash
    {
      **Rapport::RecordLink.fields(self.class.name, id),
      id: id,
      external_id: external_id,
      first_name: first_name,
      last_name: last_name,
      email: email,
      phone: phone,
      title: title,
      notes: notes,
      company_id: company_id,
      owner_id: owner_id,
      custom: sorted_custom_values,
      tags: tag_names,
      archived_at: archived_at&.utc&.iso8601,
      created_at: created_at.utc.iso8601,
      updated_at: updated_at.utc.iso8601,
      last_activity_at: last_activity_at&.utc&.iso8601
    }
  end

  private
    def company_must_exist
      errors.add(:company, :required) if company.nil?
    end
end
