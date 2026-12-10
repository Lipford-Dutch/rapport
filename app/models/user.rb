class User < ApplicationRecord
  ROLES = %w[owner member].freeze

  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :api_tokens, dependent: :destroy
  has_many :created_views, class_name: "SavedView", foreign_key: :created_by_id, inverse_of: :created_by, dependent: :nullify

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  normalizes :name, with: ->(n) { n.strip }

  validates :name, presence: true
  validates_length_when_changed :name, maximum: SHORT_TEXT_MAX
  validates :email_address, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates_length_when_changed :email_address, maximum: SHORT_TEXT_MAX
  validates :role, inclusion: { in: ROLES }
  validates :password, length: { minimum: 8 }, allow_nil: true
  validate :an_active_owner_remains, on: :update

  # The private link to this member's .ics task feed; set before validation so
  # every new member has one.
  before_validation(on: :create) { self.calendar_token ||= self.class.generate_calendar_token }
  validates :calendar_token, presence: true, uniqueness: true

  scope :active, -> { where(deactivated_at: nil) }
  scope :deactivated, -> { where.not(deactivated_at: nil) }
  scope :owners, -> { where(role: "owner") }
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
      api_tokens.unrevoked.update_all(revoked_at: Time.current)
    end
  end

  def reactivate!
    update!(deactivated_at: nil)
  end

  def promote!
    update!(role: "owner")
  end

  def demote!
    update!(role: "member")
  end

  # A member changing their own password: the current one must be right, and
  # every other browser they are signed in on is signed out.
  def change_password(current:, password:, password_confirmation:, keep: nil)
    unless authenticate(current)
      errors.add(:base, "Current password is not right")
      return false
    end
    if password.blank?
      errors.add(:password, :blank)
      return false
    end

    transaction do
      return false unless update(password: password, password_confirmation: password_confirmation)

      sessions.where.not(id: keep&.id).delete_all
      true
    end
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

  private
    # Someone must be able to manage users. Checked inside the save's own
    # write transaction, past the query cache, so two owners demoting each
    # other at once cannot both succeed.
    def an_active_owner_remains
      return unless role_in_database == "owner" && deactivated_at_in_database.nil?
      return if owner? && active?
      return if self.class.uncached { self.class.active.owners.where.not(id: id).exists? }

      errors.add(:base, "#{name} is the only active owner; make someone else an owner first")
    end
end
