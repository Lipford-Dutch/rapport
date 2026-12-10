require "digest"

# Bearer token for the HTTP MCP endpoint (/mcp) and REST API (/api/v1).
# Plaintext tokens carry the `rap_` prefix + 256 bits of random hex and are
# returned only once on creation; only the SHA-256 hex digest is stored at rest.
class ApiToken < ApplicationRecord
  TOKEN_PREFIX = "rap_"
  ACCESS_LEVELS = %w[read_only read_write].freeze
  LAST_USED_DEBOUNCE = 1.minute

  belongs_to :user
  has_many :idempotency_keys, class_name: "ApiIdempotencyKey", dependent: :delete_all

  attr_reader :plaintext_token

  normalizes :name, with: ->(v) { v.to_s.strip }
  normalizes :agent_label, with: ->(v) { v.to_s.strip.presence }
  normalizes :access_level, with: ->(v) { v.to_s.strip.downcase }

  before_validation :assign_token, on: :create

  validates :name, presence: true
  validates_length_when_changed :name, :agent_label, maximum: SHORT_TEXT_MAX
  validates :access_level, inclusion: { in: ACCESS_LEVELS }
  validates :prefix, presence: true
  validates :digest, presence: true, uniqueness: true
  validate :owner_must_be_active, on: :create

  scope :ordered, -> { order(created_at: :desc, id: :desc) }
  scope :unrevoked, -> { where(revoked_at: nil) }
  scope :active, -> { unrevoked.where("expires_at IS NULL OR expires_at > ?", Time.current) }

  def self.digest_for(raw_token)
    Digest::SHA256.hexdigest(raw_token.to_s)
  end

  def self.generate_for!(user:, name:, agent_label: nil, access_level: "read_write", expires_at: nil)
    create!(
      user: user,
      name: name,
      agent_label: agent_label,
      access_level: access_level,
      expires_at: expires_at
    )
  end

  def self.authenticate(raw_token)
    return nil unless raw_token.is_a?(String) && raw_token.start_with?(TOKEN_PREFIX)

    candidate_digest = digest_for(raw_token)
    token = includes(:user).find_by(digest: candidate_digest)
    return nil unless token
    return nil unless ActiveSupport::SecurityUtils.secure_compare(token.digest, candidate_digest)
    return nil unless token.usable?

    token
  end

  def read_only?
    access_level == "read_only"
  end

  def read_write?
    access_level == "read_write"
  end

  def revoked?
    revoked_at.present?
  end

  def expired?(at: Time.current)
    expires_at.present? && expires_at <= at
  end

  def usable?(at: Time.current)
    !revoked? && !expired?(at: at) && user&.active? == true
  end

  def revoke!
    update!(revoked_at: Time.current) unless revoked?
    self
  end

  def touch_last_used!(at: Time.current)
    return if last_used_at.present? && last_used_at > (at - LAST_USED_DEBOUNCE)

    update_column(:last_used_at, at)
  end

  def effective_agent_name(fallback: nil)
    agent_label.presence || fallback.presence
  end

  def to_cli_hash(include_plaintext: false)
    payload = {
      id: id,
      user_id: user_id,
      user_email: user&.email_address,
      name: name,
      agent_label: agent_label,
      access_level: access_level,
      prefix: prefix,
      expires_at: expires_at&.utc&.iso8601,
      last_used_at: last_used_at&.utc&.iso8601,
      revoked_at: revoked_at&.utc&.iso8601,
      active: usable?,
      created_at: created_at.utc.iso8601
    }
    payload[:token] = plaintext_token if include_plaintext && plaintext_token.present?
    payload
  end

  private
    def assign_token
      return if digest.present?

      raw = "#{TOKEN_PREFIX}#{SecureRandom.hex(32)}"
      @plaintext_token = raw
      self.prefix = raw[0, 12]
      self.digest = self.class.digest_for(raw)
    end

    def owner_must_be_active
      return if user.nil? || user.active?

      errors.add(:user, "is deactivated and cannot receive API tokens")
    end
end
