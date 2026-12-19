# Rapport's record of one Link v1 connection with another install (SPEC §5,
# §6). Each side issues the credentials for its own inbound direction: the
# token the peer presents here is kept only as a SHA-256 digest, and the
# credentials Rapport presents or signs with are encrypted at rest.
class LinkConnection < ApplicationRecord
  STATUSES = %w[active paused revoked].freeze
  PAUSE_REASONS = %w[restore owner delivery_failures].freeze
  REVOKE_REASONS = %w[owner peer_revoked].freeze
  ROLES = %w[issuer initiator].freeze
  # A disconnect keeps trying to tell the peer for this long (SPEC §6.2).
  PEER_REVOKE_WINDOW = 24.hours
  DEAD_DELIVERIES_BEFORE_PAUSE = 3

  belongs_to :created_by, class_name: "User", optional: true
  has_many :linked_records, dependent: :delete_all
  has_many :outbox_events, class_name: "LinkOutboxEvent", dependent: :delete_all
  has_many :received_events, class_name: "LinkReceivedEvent", dependent: :delete_all

  validates :public_id, presence: true, uniqueness: true, format: { with: /\Aconn_[0-9A-Za-z]{10,64}\z/ }
  validates :role, inclusion: { in: ROLES }
  validates :status, inclusion: { in: STATUSES }
  validates :peer_app, format: { with: /\A[a-z][a-z0-9-]{1,31}\z/ }
  validates :peer_instance_id, format: { with: /\Ainst_[0-9A-Za-z]{16,40}\z/ }
  validates :peer_origin, :local_origin, presence: true
  validate :reason_matches_status

  scope :not_revoked, -> { where.not(status: "revoked") }
  scope :active, -> { where(status: "active") }
  scope :ordered, -> { order(created_at: :desc, id: :desc) }

  STATUSES.each { |name| define_method(:"#{name}?") { status == name } }

  def self.authenticate(raw_token)
    return nil unless raw_token.to_s.start_with?(Rapport::Link::Tokens::TOKEN_PREFIX)

    find_by(inbound_token_digest: Rapport::Link::Tokens.digest(raw_token))
  end

  # Link features stay invisible until the owner made a connection (SPEC §2.1).
  def self.any_usable?
    not_revoked.exists?
  end

  def self.cairn
    not_revoked.where(peer_app: "cairn").ordered
  end

  # Credentials, decrypted only when used.
  def outbound_token = Rapport::Link::Vault.decrypt(outbound_token_ciphertext)
  def outbound_signing_secret = Rapport::Link::Vault.decrypt(outbound_signing_secret_ciphertext)
  def inbound_signing_secret = Rapport::Link::Vault.decrypt(inbound_signing_secret_ciphertext)

  def outbound_token=(value)
    self.outbound_token_ciphertext = Rapport::Link::Vault.encrypt(value)
  end

  def outbound_signing_secret=(value)
    self.outbound_signing_secret_ciphertext = Rapport::Link::Vault.encrypt(value)
  end

  def inbound_signing_secret=(value)
    self.inbound_signing_secret_ciphertext = Rapport::Link::Vault.encrypt(value)
  end

  def inbound_token=(value)
    self.inbound_token_digest = Rapport::Link::Tokens.digest(value)
  end

  def cairn?
    peer_app == "cairn"
  end

  def peer_name
    peer_app.to_s.capitalize
  end

  def label
    "#{peer_name} at #{peer_origin.sub(%r{\Ahttps?://}, '')}"
  end

  # Server-to-server calls go to server_origin when present (SPEC §3.2).
  def peer_base
    peer_server_origin.presence || peer_origin
  end

  def granted_to_peer?(scope)
    Array(scopes_granted_to_peer).include?(scope.to_s)
  end

  def granted_by_peer?(scope)
    Array(scopes_granted_by_peer).include?(scope.to_s)
  end

  # Pushes go only to a peer that takes them and granted events:write.
  def pushes?
    peer_receives_push? && granted_by_peer?("events:write")
  end

  def can_start_cairn_projects?
    active? && cairn? && granted_by_peer?("projects:write")
  end

  # An outbound call on this connection. Only an active connection calls out
  # (SPEC §6.2); a paused one keeps filling its outbox.
  def call_peer(method, path, body: nil, headers: {}, timeout: Rapport::Link::CALL_TIMEOUT, require_active: true, base_path: Rapport::Link::BASE_PATH)
    if require_active && !active?
      raise Rapport::Link::Client::Failure.new(:inactive, "The connection is #{status}; nothing is sent until it is resumed.")
    end
    token = outbound_token
    raise Rapport::Link::Client::Failure.new(:credentials, "This connection's credentials cannot be read; pair again.") unless token

    Rapport::Link::Client.call(method, peer_base, "#{base_path}#{path}",
      allow_private: allow_private?, token: token, body: body, headers: headers, timeout: timeout)
  end

  # GET/DELETE /api/link/v1/connection document (connection.schema.json).
  def to_link_document
    doc = {
      protocol: Rapport::Link::PROTOCOL,
      id: public_id,
      status: status,
      status_reason: active? ? nil : status_reason,
      local: { app: Rapport::Link::APP, version: Rapport::Link.version, instance_id: LinkIdentity.instance_id },
      peer: peer_identity,
      scopes: { granted_to_peer: Array(scopes_granted_to_peer), granted_by_peer: Array(scopes_granted_by_peer) },
      created_at: created_at.utc.iso8601,
      updated_at: updated_at.utc.iso8601
    }
    doc[:paused_at] = paused_at.utc.iso8601 if paused? && paused_at
    doc[:revoked_at] = revoked_at.utc.iso8601 if revoked? && revoked_at
    doc
  end

  def peer_identity
    identity = { app: peer_app, version: peer_version, instance_id: peer_instance_id, origin: peer_origin }
    identity[:server_origin] = peer_server_origin if peer_server_origin.present?
    identity[:receives_push] = peer_receives_push
    identity
  end

  def pause!(reason)
    raise ArgumentError, "unknown pause reason #{reason}" unless PAUSE_REASONS.include?(reason.to_s)
    return false if revoked?

    update!(status: "paused", status_reason: reason.to_s, paused_at: Time.current)
  end

  # Resume from paused (SPEC §6.2): the peer must still report active (or
  # paused for a reason on its side) with the instance_id it paired with.
  # Then pending deliveries go out again.
  def resume!
    raise Rapport::Link::Client::Failure.new(:inactive, "Only a paused connection can be resumed.") unless paused?

    response = call_peer(:get, "/connection", require_active: false)
    document = response.json
    unless response.success? && document.is_a?(Hash) && Rapport::Link::Contract.valid?("connection", document)
      code = response.error_code || "HTTP #{response.status}"
      raise Rapport::Link::Client::Failure.new(:peer, "#{peer_name} did not confirm the connection (#{code}).")
    end
    if document.dig("local", "instance_id") != peer_instance_id
      raise Rapport::Link::Client::Failure.new(:peer, "The app at #{peer_origin} is a different install from the one paired with.")
    end
    unless %w[active paused].include?(document["status"])
      raise Rapport::Link::Client::Failure.new(:peer, "#{peer_name} reports this connection as #{document['status']}.")
    end

    update!(status: "active", status_reason: nil, paused_at: nil, consecutive_dead_deliveries: 0, last_error: nil, last_error_at: nil)
    outbox_events.where(delivery_state: "pending").update_all(next_attempt_at: nil)
    LinkDeliveryJob.perform_later(id) if pushes?
    true
  end

  # The peer called DELETE /connection (SPEC §6.1). Idempotent.
  def revoke_by_peer!
    return self if revoked?

    update!(status: "revoked", status_reason: "peer_revoked", revoked_at: Time.current,
      outbound_token_ciphertext: nil, outbound_signing_secret_ciphertext: nil, inbound_signing_secret_ciphertext: nil)
    self
  end

  # The owner disconnected: revoked here at once, the peer told (best effort,
  # retried for 24 hours), then both credential sets destroyed (SPEC §6.2).
  def disconnect!
    return if revoked?

    update!(status: "revoked", status_reason: "owner", revoked_at: Time.current, peer_revoke_pending: true)
    LinkPeerRevokeJob.perform_later(id)
  end

  # Revoked on this side only, without calling the peer: the right action on
  # a restored copy, which must not cut off the live install (SPEC §6.2).
  def forget!
    update!(status: "revoked", status_reason: "owner", revoked_at: revoked_at || Time.current, peer_revoke_pending: false)
    wipe_credentials!
  end

  def wipe_credentials!
    update!(inbound_token_digest: nil, inbound_signing_secret_ciphertext: nil,
      outbound_token_ciphertext: nil, outbound_signing_secret_ciphertext: nil, peer_revoke_pending: false)
  end

  def record_error!(message)
    update_columns(last_error: message.to_s.truncate(500), last_error_at: Time.current)
  end

  # After three dead deliveries in a row the connection pauses itself.
  def record_dead_delivery!
    increment!(:consecutive_dead_deliveries)
    pause!("delivery_failures") if active? && consecutive_dead_deliveries >= DEAD_DELIVERIES_BEFORE_PAUSE
  end

  # A URL on this connection's peer origin (SPEC §3.2, §7 caller rules).
  def peer_url?(url)
    Rapport::Link::Origin.same?(url, peer_origin)
  end

  private
    def reason_matches_status
      case status
      when "active" then errors.add(:status_reason, "must be empty while active") if status_reason.present?
      when "paused" then errors.add(:status_reason, "is not a pause reason") unless PAUSE_REASONS.include?(status_reason)
      when "revoked" then errors.add(:status_reason, "is not a revoke reason") unless REVOKE_REASONS.include?(status_reason)
      end
    end
end
