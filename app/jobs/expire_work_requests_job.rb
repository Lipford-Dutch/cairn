# Fails or requeues work requests a connector lost (WorkRequest::Expiry), so
# an item stops saying queued or started when no connector will report on it.
class ExpireWorkRequestsJob < ApplicationJob
  queue_as :default

  def perform
    WorkRequest.expire_overdue
  end
end
