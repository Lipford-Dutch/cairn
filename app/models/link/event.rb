# The outbox (SPEC §8): one row per event per connection, written in the same
# transaction as the change it reports, because its links are the peer's own
# records. Pushes (Link::DeliverEventJob) and the pull feed
# (GET /api/link/v1/events) both read from here. Kept for at least seven days.
class Link::Event < ApplicationRecord
  RETENTION = 7.days
  STATES = %w[ pending delivered dead skipped ].freeze

  belongs_to :connection, class_name: "Link::Connection", foreign_key: :link_connection_id, inverse_of: :events

  validates :delivery_state, inclusion: { in: STATES }

  scope :oldest_first, -> { order(:id) }
  scope :expired, -> { where(created_at: ...RETENTION.ago) }

  def envelope
    JSON.parse(body)
  end

  # The pull feed's cursor for this event: opaque and URL-safe.
  def cursor
    "e#{id}"
  end

  # Drops what Link v1 no longer needs: outbox events past retention that
  # are not waiting to be pushed, received event ids as old, and command keys
  # older than a day.
  def self.prune!
    expired.where.not(delivery_state: "pending").delete_all
    Link::ReceivedEvent.where(created_at: ...RETENTION.ago).delete_all
    Link::IdempotencyKey.where(created_at: ...Link::IdempotencyKey::KEEP_FOR.ago).delete_all
  end

  def self.id_from_cursor(cursor)
    cursor.to_s[/\Ae(\d{1,19})\z/, 1]&.to_i
  end
end
