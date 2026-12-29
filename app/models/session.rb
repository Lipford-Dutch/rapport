# One signed-in browser. updated_at is when it was last used (to the hour):
# a session unused for LIFETIME is over, and using it starts that time again.
# Its cookie holds the id and a secret of its own, which starts with a letter;
# only a digest of the secret is kept here.
class Session < ApplicationRecord
  LIFETIME = 30.days
  REFRESH_EVERY = 1.hour
  COOKIE = :rapport_sign_in

  belongs_to :user

  attr_reader :secret # known only to the object that made the session

  before_validation(on: :create) do
    @secret = SecureRandom.alphanumeric(1, chars: [ *"a".."z" ]) + SecureRandom.base58(32)
    self.secret_digest = self.class.digest(@secret)
  end

  scope :live, -> { where(updated_at: LIFETIME.ago..) }

  def self.digest(secret) = OpenSSL::Digest::SHA256.hexdigest(secret)

  # The session a signed cookie's value opens, or nil. One that is over, or
  # whose member is no longer active, is removed.
  def self.resume(cookie_value)
    return unless cookie_value in [ Integer => id, String => secret ]

    session = includes(:user).find_by(id: id)
    return unless session && ActiveSupport::SecurityUtils.secure_compare(session.secret_digest, digest(secret))
    return session if session.user.active? && !session.expired?

    session.destroy
    nil
  end

  def cookie_value = [ id, secret ]

  def expired?
    updated_at < LIFETIME.ago
  end

  def refresh_due?
    updated_at < REFRESH_EVERY.ago
  end
end
