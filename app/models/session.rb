# A signed-in browser. A session lasts LIFETIME from when it was last used
# (decided in M12): each use at most once an hour moves that on, and the
# cookie's expiry with it, so someone who uses Cairn stays signed in and a
# browser left unused for a month is signed out. ExpireSessionsJob removes
# the old rows.
class Session < ApplicationRecord
  LIFETIME = 30.days
  REFRESH_AFTER = 1.hour

  belongs_to :member
  # Push stops for a device once its session ends (M10).
  has_many :push_subscriptions, dependent: :delete_all

  scope :expired, -> { where(updated_at: ...LIFETIME.ago) }

  # The live session with this id, or nil; a use refreshes it.
  def self.resume(id)
    return if id.blank?
    session = where(updated_at: LIFETIME.ago..).find_by(id: id)
    session&.refresh
    session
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
