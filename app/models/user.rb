class User < ApplicationRecord
  ROLES = %w[owner member].freeze

  has_secure_password
  has_many :sessions, dependent: :destroy

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  normalizes :name, with: ->(n) { n.strip }

  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  validates :email_address, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates_length_when_changed :email_address, maximum: SHORT_TEXT_MAX
  validates :role, inclusion: { in: ROLES }
  validates :password, length: { minimum: 8 }, allow_nil: true

  # The private link to this member's .ics task feed; set before validation so
  # every new member has one.
  before_validation(on: :create) { self.calendar_token ||= self.class.generate_calendar_token }
  validates :calendar_token, presence: true, uniqueness: true

  scope :active, -> { where(deactivated_at: nil) }
  scope :deactivated, -> { where.not(deactivated_at: nil) }
  scope :ordered, -> { order(:id) }

  # Creates the first owner atomically; returns nil if any user already exists.
  # The transaction takes SQLite's write lock before the check, and the check
  # skips the query cache: a request that saw no users earlier would otherwise
  # be answered from the cache after another request created the owner.
  def self.create_initial_owner(attributes)
    transaction do
      connection.materialize_transactions
      return nil if uncached { exists? }

      create(attributes.to_h.merge(role: "owner"))
    end
  end

  def self.generate_calendar_token
    SecureRandom.urlsafe_base64(24)
  end

  # A new token breaks every calendar subscribed to the old link.
  def rotate_calendar_token!
    update!(calendar_token: self.class.generate_calendar_token)
  end

  def owner?
    role == "owner"
  end

  def member?
    role == "member"
  end

  def active?
    deactivated_at.nil?
  end

  def deactivated?
    deactivated_at.present?
  end

  def deactivate!
    transaction do
      update!(deactivated_at: Time.current)
      sessions.delete_all
    end
  end

  def reactivate!
    update!(deactivated_at: nil)
  end

  def reset_password(password:, password_confirmation: nil)
    if password.blank?
      errors.add(:password, :blank)
      return false
    end

    attrs = { password: password }
    attrs[:password_confirmation] = password_confirmation unless password_confirmation.nil?
    transaction do
      return false unless update(attrs)

      sessions.delete_all
      true
    end
  end
end
