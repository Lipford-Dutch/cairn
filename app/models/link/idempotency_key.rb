# A command a peer sent with an Idempotency-Key (SPEC §3.1), and how it was
# answered, kept for a day per connection: the same key and body answers the
# same again; the same key with a different body, or while the first still
# runs, is 409 idempotency_conflict.
class Link::IdempotencyKey < ApplicationRecord
  KEEP_FOR = 1.day
  RUNNING_FOR = 10.minutes
  MAX_LENGTH = 255

  belongs_to :connection, class_name: "Link::Connection", foreign_key: :link_connection_id

  class Conflict < StandardError; end

  # The key for this request: new (no status yet) to be finished or
  # released, or the answered one to replay. Raises Conflict.
  def self.take!(connection, key, fingerprint)
    stale = where(connection: connection, key: key)
    stale.where(created_at: ...KEEP_FOR.ago).or(stale.where(status: nil, created_at: ...RUNNING_FOR.ago)).delete_all
    create!(connection: connection, key: key, fingerprint: fingerprint)
  rescue ActiveRecord::RecordNotUnique
    found = find_by(connection: connection, key: key) or retry
    raise Conflict, "This Idempotency-Key was used for a different request." unless found.fingerprint == fingerprint
    raise Conflict, "A request with this Idempotency-Key is still running." if found.status.nil?

    found
  end

  def self.fingerprint(method, path, body)
    OpenSSL::Digest::SHA256.hexdigest([ method, path, body ].join("\n"))
  end

  def replay?
    status.present?
  end
end
