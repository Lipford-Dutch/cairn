# Tells a connected app its connection was disconnected here (SPEC §6.2):
# DELETE /api/link/v1/connection with the token it issued, tried for a day,
# after which, or once it answered, that token is destroyed too.
class Link::DisconnectJob < ApplicationJob
  queue_as :default

  WAIT = 1.hour
  TRY_FOR = 24.hours

  discard_on ActiveJob::DeserializationError

  def perform(connection)
    return if connection.outgoing_token.blank?
    return connection.forget_outgoing_token! if connection.revoked_at && connection.revoked_at < TRY_FOR.ago

    answer = connection.client.delete("#{Link::BASE_PATH}/connection")
    return connection.forget_outgoing_token! if answer.success? || answer.status.in?([ 401, 404 ])

    self.class.set(wait: WAIT).perform_later(connection)
  rescue Link::Client::Failed
    self.class.set(wait: WAIT).perform_later(connection)
  end
end
