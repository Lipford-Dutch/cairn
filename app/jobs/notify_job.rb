# Tells the members an event or a mention concerns (see Notifier).
class NotifyJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  def perform(source)
    Notifier.new(source).notify
  end
end
