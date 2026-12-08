# Delivers notifications to the members selected when a message is published.
class NotifyPublishedJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  def perform(message, member_ids, actor)
    recipients = Member.where(id: member_ids).to_a
    Notifier.notify_published(message, recipients: recipients, actor: actor)
  end
end
