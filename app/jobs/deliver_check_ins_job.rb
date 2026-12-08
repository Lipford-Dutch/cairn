# Runs every 15 minutes (config/recurring.yml) to find active, unpaused
# check-ins on non-archived projects whose scheduled date/time has arrived,
# advancing next_ask_on idempotently and notifying active participants.
class DeliverCheckInsJob < ApplicationJob
  queue_as :default

  def perform(now: Time.current)
    delivered = 0
    CheckIn.due.includes(:project, :participants).find_each do |check_in|
      delivered += 1 if check_in.deliver!(now: now)
    end
    delivered
  end
end
