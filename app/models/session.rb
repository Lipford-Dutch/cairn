# A signed-in browser. A session lasts LIFETIME from when it was last used
# (decided in M12): each use at most once an hour moves that on, and the
# cookie's expiry with it, so someone who uses Cairn stays signed in and a
# browser left unused for a month is signed out. ExpireSessionsJob removes
# the old rows.
class Session < ApplicationRecord
  LIFETIME = 30.days
  REFRESH_AFTER = 1.hour
  # The signed cookie that holds a session's token.
  COOKIE = :cairn_session_id

  # In its cookie. Never the id: a restored backup starts numbering again
  # where it was, and a browser signed out by it would become whoever is given
  # its number next.
  has_secure_token :token, length: 36

  belongs_to :member
  # Push stops for a device once its session ends (M10).
  has_many :push_subscriptions, dependent: :delete_all

  scope :expired, -> { where(updated_at: ...LIFETIME.ago) }

  # The live session a token names, or nil; a use refreshes it.
  def self.resume(token)
    return if token.blank?
    session = where(updated_at: LIFETIME.ago..).find_by(token: token.to_s)
    session&.refresh
    session
  end

  # The live session a browser's signed cookie names, or nil.
  def self.from_cookies(cookies)
    resume(cookies.signed[COOKIE])
  end

  def self.expire_old
    expired.find_each(&:destroy)
  end

  def expires_at
    updated_at + LIFETIME
  end

  # Moves the expiry on, at most once per REFRESH_AFTER.
  def refresh
    @refreshed = touch if updated_at <= REFRESH_AFTER.ago
  end

  # Did this use move the expiry on? Then the cookie's expiry moves too.
  def refreshed?
    @refreshed.present?
  end
end
