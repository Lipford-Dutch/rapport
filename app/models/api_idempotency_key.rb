require "digest"
require "json"

# Stores idempotent responses for mutating /api/v1 requests keyed by
# (api_token_id, Idempotency-Key). Request bodies are canonicalized before
# hashing so key ordering or whitespace differences do not cause false 422s.
class ApiIdempotencyKey < ApplicationRecord
  TTL = 24.hours
  MAX_KEY_LENGTH = 255

  belongs_to :api_token

  validates :idempotency_key, presence: true, length: { maximum: MAX_KEY_LENGTH }
  validates :http_method, :request_path, :request_fingerprint, :response_content_type, presence: true
  validates :response_status, presence: true
  validates :expires_at, presence: true

  scope :expired, ->(at = Time.current) { where(expires_at: ..at) }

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
