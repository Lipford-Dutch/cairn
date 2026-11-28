# Sends one push message to one device (see PushSubscription::Delivery).
class PushJob < ApplicationJob
  retry_on PushSubscription::Delivery::Unavailable, wait: :polynomially_longer, attempts: 5
  retry_on Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, wait: :polynomially_longer, attempts: 5
  discard_on ActiveJob::DeserializationError

  def perform(subscription, payload)
    subscription.deliver(payload)
  end
end
