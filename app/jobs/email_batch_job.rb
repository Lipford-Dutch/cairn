# Sends a member's waiting notifications in one email (see Notification).
class EmailBatchJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  def perform(member)
    Notification.send_pending_email(member)
  end
end
