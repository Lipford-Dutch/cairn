# The pull feed (SPEC §8.3): the events in a connection's outbox, oldest
# first, after an opaque cursor. A cursor whose event was pruned (older than
# the seven days kept) is cursor_expired; the caller refreshes its previews
# and starts again without one.
class Link::Feed
  DEFAULT_LIMIT = 50
  MAX_LIMIT = 100

  def initialize(connection)
    @connection = connection
  end

  def page(after: nil, limit: nil)
    limit = parse_limit(limit)
    scope = @connection.events.oldest_first
    if after.present?
      id = Link::Event.id_from_cursor(after) or raise Link::Error.new("invalid_request", "That is not a cursor from this feed.", status: 400)
      unless @connection.events.exists?(id: id)
        raise Link::Error.new("cursor_expired", "That cursor is older than the events kept; refresh and read the feed from the start.", status: 410)
      end
      scope = scope.where(id: (id + 1)..)
    end

    events = scope.limit(limit + 1).to_a
    has_more = events.size > limit
    events = events.first(limit)
    { protocol: Link::PROTOCOL, events: events.map(&:envelope),
      next_cursor: events.last&.cursor || after.presence, has_more: has_more }
  end

  private
    def parse_limit(limit)
      return DEFAULT_LIMIT if limit.blank?

      value = Integer(limit.to_s, 10, exception: false)
      raise Link::Error.new("invalid_request", "limit is a whole number from 1 to #{MAX_LIMIT}.", status: 400) unless value&.between?(1, MAX_LIMIT)
      value
    end
end
