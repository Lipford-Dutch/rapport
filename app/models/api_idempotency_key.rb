require "digest"
require "json"

# Stores idempotent responses for mutating /api/v1 requests keyed by
# (api_token_id, Idempotency-Key). A pending row (`in_progress: true`) is
# inserted inside the unique index before the action runs so concurrent
# requests with the same key never double-execute or double-render.
class ApiIdempotencyKey < ApplicationRecord
  TTL = 24.hours
  IN_PROGRESS_TTL = 5.minutes
  MAX_KEY_LENGTH = 255

  ReservationResult = Data.define(:state, :record)

  belongs_to :api_token

  validates :idempotency_key, presence: true, length: { maximum: MAX_KEY_LENGTH }
  validates :http_method, :request_path, :request_fingerprint, :response_content_type, presence: true
  validates :response_status, presence: true
  validates :expires_at, presence: true

  scope :expired, ->(at = Time.current) { where(expires_at: ..at) }

  # Atomically reserves `(api_token, idempotency_key)` before an action runs.
  # Returns a ReservationResult with `state` one of:
  # - :reserved    — caller owns the pending row and must call #complete! or #release!
  # - :replay      — completed row with matching fingerprint
  # - :in_progress — another request with matching fingerprint is still running
  # - :conflict    — key was already used with a different method, path, or body
  def self.reserve!(api_token:, idempotency_key:, http_method:, request_path:, request_fingerprint:)
    attempts = 0
    begin
      attempts += 1
      api_token.idempotency_keys.where(idempotency_key: idempotency_key).expired.delete_all

      record = api_token.idempotency_keys.create!(
        idempotency_key: idempotency_key,
        http_method: http_method,
        request_path: request_path,
        request_fingerprint: request_fingerprint,
        in_progress: true,
        response_status: 0,
        response_content_type: "application/json",
        response_body: "",
        expires_at: IN_PROGRESS_TTL.from_now
      )
      ReservationResult.new(state: :reserved, record: record)
    rescue ActiveRecord::RecordNotUnique
      existing = api_token.idempotency_keys.find_by(idempotency_key: idempotency_key)
      if existing.nil?
        retry if attempts < 3
        return ReservationResult.new(state: :in_progress, record: nil)
      end

      if existing.expires_at <= Time.current
        where(id: existing.id).expired.delete_all
        retry if attempts < 3
      end

      if existing.request_fingerprint != request_fingerprint
        ReservationResult.new(state: :conflict, record: existing)
      elsif existing.in_progress?
        ReservationResult.new(state: :in_progress, record: existing)
      else
        ReservationResult.new(state: :replay, record: existing)
      end
    end
  end

  def complete!(status:, content_type:, body:)
    update!(
      in_progress: false,
      response_status: status,
      response_content_type: content_type.presence || "application/json",
      response_body: body.to_s,
      expires_at: TTL.from_now
    )
  end

  def release!
    self.class.where(id: id, in_progress: true).delete_all
  end

  def self.fingerprint(method:, path:, raw_body:)
    canonical_body = canonicalize_body(raw_body)
    Digest::SHA256.hexdigest("#{method.to_s.upcase}\n#{path}\n#{canonical_body}")
  end

  def self.canonicalize_body(raw_body)
    text = raw_body.to_s
    return "" if text.strip.empty?

    parsed = JSON.parse(text)
    JSON.generate(deep_sort(parsed))
  rescue JSON::ParserError
    text
  end

  def self.deep_sort(value)
    case value
    when Hash
      value.keys.sort.each_with_object({}) { |k, h| h[k] = deep_sort(value[k]) }
    when Array
      value.map { |item| deep_sort(item) }
    else
      value
    end
  end

  def self.prune_expired!
    expired.delete_all
  end
end
