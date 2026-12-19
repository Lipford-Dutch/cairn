# Pushes one outbox event to a connected app (SPEC §8.2): a POST of the
# envelope, as written, with the token the peer issued and Standard Webhooks
# headers signed with the secret the peer issued (webhook-id is the event id,
# the same on every attempt; the timestamp is fresh each time). A failure is
# tried again after 1 minute, 5, 30, 2 hours, 6 and 12, honouring Retry-After
# on 429 and 503; a 400, 401 or 403 is not, and is shown to the owner. After
# the last attempt the delivery is dead (the event stays in the pull feed),
# and three dead deliveries in a row pause the connection.
class Link::DeliverEventJob < ApplicationJob
  queue_as :default

  RETRIES = [ 1.minute, 5.minutes, 30.minutes, 2.hours, 6.hours, 12.hours ].freeze
  FINAL = [ 400, 401, 403 ].freeze
  DEAD_TO_PAUSE = 3

  discard_on ActiveJob::DeserializationError

  # Sends a connection's waiting events again, oldest first, once it is resumed.
  def self.resume_outbox(connection)
    connection.events.where(delivery_state: "pending").oldest_first.find_each { |event| perform_later(event) }
  end

  def perform(event)
    event.reload
    connection = event.connection
    return unless event.delivery_state == "pending"
    return event.update!(delivery_state: "skipped") unless connection.push_target?
    return unless connection.pushes?

    deliver(event, connection)
  end

  private
    def deliver(event, connection)
      body = event.body
      headers = Link::Signature.headers(connection.outgoing_signing_secret, event.event_id, body)
      answer = connection.client.post("#{Link::BASE_PATH}/events", body, headers: headers)
      event.increment!(:attempts)
      if answer.success?
        delivered(event, connection)
      elsif FINAL.include?(answer.status)
        dead(event, connection, "#{answer.status} #{answer.error_code}".strip)
      else
        retry_later(event, connection, "#{answer.status} #{answer.error_code}".strip, retry_after(answer))
      end
    rescue Link::Client::Failed => error
      event.increment!(:attempts)
      retry_later(event, connection, error.message, nil)
    end

    def delivered(event, connection)
      event.update!(delivery_state: "delivered", delivered_at: Time.current, last_error: nil)
      connection.update_columns(last_delivered_at: Time.current, dead_deliveries: 0, last_error: nil, updated_at: Time.current)
    end

    def retry_later(event, connection, error, wait)
      wait ||= RETRIES[event.attempts - 1]
      return dead(event, connection, error) if wait.nil?

      event.update!(last_error: error.truncate(250))
      self.class.set(wait: wait).perform_later(event)
    end

    def dead(event, connection, error)
      event.update!(delivery_state: "dead", last_error: error.truncate(250))
      dead = connection.dead_deliveries + 1
      connection.update_columns(dead_deliveries: dead, last_error: "Pushing an event failed: #{error}".truncate(250), updated_at: Time.current)
      connection.update!(status: "paused", status_reason: "delivery_failures", paused_at: Time.current) if dead >= DEAD_TO_PAUSE && connection.active?
    end

    def retry_after(answer)
      return unless answer.status.in?([ 429, 503 ])

      seconds = Integer(Array(answer.headers["retry-after"]).first.to_s, 10, exception: false)
      seconds.seconds if seconds&.between?(1, 12.hours.to_i)
    end
end
