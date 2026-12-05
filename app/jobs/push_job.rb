# Sends one push message to one device (see PushSubscription::Delivery). A
# notification's push is dropped if its member may no longer see what it is
# about; a test push has no notification.
class PushJob < ApplicationJob
  retry_on PushSubscription::Delivery::Unavailable, wait: :polynomially_longer, attempts: 5
  retry_on Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, wait: :polynomially_longer, attempts: 5
  discard_on ActiveJob::DeserializationError
  # The push keys cannot be read: no retry helps until the owner fixes them.
  discard_on Cairn::Vapid::Unreadable do |_job, error|
    Rails.logger.error(error.message)
  end

  def perform(subscription, payload, notification = nil)
    return if notification && !notification.deliverable?

    subscription.deliver(payload)
  end
end
