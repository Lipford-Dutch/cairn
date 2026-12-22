# A signed-in browser. A session lasts LIFETIME from when it was last used
# (decided in M12): each use at most once an hour moves that on, and the
# cookie's expiry with it, so someone who uses Cairn stays signed in and a
# browser left unused for a month is signed out. ExpireSessionsJob removes
# the old rows.
class Session < ApplicationRecord
  LIFETIME = 30.days
  REFRESH_AFTER = 1.hour
  # The signed cookie that names a session (#cookie_value). It was session_id
  # until v0.5, a name other apps on the same host use too, so one signed the
  # other out. LEGACY_COOKIE is still read, when COOKIE is not sent, for one
  # release, and swapped for COOKIE on first use; then it can go.
  COOKIE = :cairn_session_id
  LEGACY_COOKIE = :session_id

  # In its cookie. Never the id: a restored backup starts numbering again
  # where it was, and a browser signed out by it would become whoever is given
  # its number next.
  has_secure_token :token, length: 36

  belongs_to :member
  # Push stops for a device once its session ends (M10).
  has_many :push_subscriptions, dependent: :delete_all

  scope :expired, -> { where(updated_at: ...LIFETIME.ago) }

  # The live session a cookie's value names, or nil; a use refreshes it. A
  # number is a session from before there were tokens, and only ever one that
  # has none.
  def self.resume(value)
    return if value.blank?
    session = where(updated_at: LIFETIME.ago..).find_by(value.is_a?(Integer) ? { id: value, token: nil } : { token: value.to_s })
    session&.refresh
    session
  end

  # The live session a browser's signed cookies name, and which cookie named
  # it. COOKIE comes first: when it is sent, LEGACY_COOKIE is not looked at,
  # so an old cookie can never stand in for a newer one that has ended.
  def self.from_cookies(cookies)
    name = !cookies[COOKIE].to_s.empty? || cookies.signed[COOKIE].present? ? COOKIE : LEGACY_COOKIE
    [ resume(cookies.signed[name]), name ]
  end

  def self.expire_old
    expired.find_each(&:destroy)
  end

  def cookie_value
    token || id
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
