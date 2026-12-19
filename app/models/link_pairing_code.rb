# A one-use Link v1 pairing code (SPEC §5.1, §5.3): ldpair_ + 24 base58
# characters, valid ten minutes, stored as a SHA-256 digest beside an
# 8-character lookup, voided after five failed attempts against it.
class LinkPairingCode < ApplicationRecord
  LIFETIME = 10.minutes
  MAX_FAILED_ATTEMPTS = 5

  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :link_connection, optional: true

  attr_reader :code

  validates :lookup, presence: true, uniqueness: true
  validates :code_digest, :local_origin, :expires_at, presence: true

  scope :outstanding, ->(now = Time.current) { where(used_at: nil, voided_at: nil).where("expires_at > ?", now) }

  # Mints a code; the plain code is readable once, on the returned record.
  def self.mint!(scopes:, allow_private:, receives_push:, local_origin:, local_server_origin: nil, by: nil)
    code = Rapport::Link::Tokens.pairing_code
    lookup, digest = Rapport::Link::Tokens.split_code(code)
    record = create!(
      lookup: lookup, code_digest: digest, scopes: Rapport::Link.scope_list(scopes) & Rapport::Link::OFFERED_SCOPES,
      allow_private: allow_private, receives_push: receives_push,
      local_origin: local_origin, local_server_origin: local_server_origin.presence,
      expires_at: LIFETIME.from_now, created_by: by
    )
    record.instance_variable_set(:@code, code)
    record
  end

  # The outstanding code a presented code names, or nil. A wrong secret for
  # a known lookup counts against that code; the fifth voids it. Every kind
  # of failure looks the same to the caller.
  def self.find_presented(code)
    lookup, digest = Rapport::Link::Tokens.split_code(code)
    return nil unless lookup

    record = outstanding.find_by(lookup: lookup)
    return nil unless record

    if ActiveSupport::SecurityUtils.secure_compare(record.code_digest, digest)
      record
    else
      record.register_failure!
      nil
    end
  end

  def register_failure!
    self.class.where(id: id).update_all([ "failed_attempts = failed_attempts + 1, updated_at = ?", Time.current ])
    self.class.where(id: id, voided_at: nil).where("failed_attempts >= ?", MAX_FAILED_ATTEMPTS).update_all(voided_at: Time.current)
  end

  # Spends the code in one conditional update: unused, not void, unexpired.
  def consume!(now = Time.current)
    self.class.outstanding(now).where(id: id).update_all(used_at: now, updated_at: now) == 1
  end

  def state(now = Time.current)
    return "used" if used_at
    return "void" if voided_at
    return "expired" if expires_at <= now

    "open"
  end
end
