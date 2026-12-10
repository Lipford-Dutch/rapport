# One signed-in browser. updated_at is when it was last used (to the hour):
# a session unused for LIFETIME is over, and using it starts that time again.
class Session < ApplicationRecord
  LIFETIME = 30.days
  REFRESH_EVERY = 1.hour
  COOKIE = :rapport_session_id
  # The name before v0.3, which other apps on the same host also use. Read for
  # one release so nobody is signed out by the update; then remove it.
  LEGACY_COOKIE = :session_id

  belongs_to :user

  scope :live, -> { where(updated_at: LIFETIME.ago..) }

  # [session, cookie name] from a signed cookie jar, or nil. A legacy cookie
  # counts only when this app signed it, and whatever its age: sessions made
  # before the limit never recorded when they were last used.
  def self.from_cookies(signed)
    if (session = lookup(signed[COOKIE]))
      return [ session, COOKIE ] unless session.expired?

      session.destroy
    end
    session = lookup(signed[LEGACY_COOKIE])
    [ session, LEGACY_COOKIE ] if session
  end

  def self.lookup(id)
    includes(:user).find_by(id: id) if id
  end
  private_class_method :lookup

  def expired?
    updated_at < LIFETIME.ago
  end

  def refresh_due?
    updated_at < REFRESH_EVERY.ago
  end
end
