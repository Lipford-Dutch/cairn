# Removes sessions unused for Session::LIFETIME (M12), daily in config/recurring.yml.
class ExpireSessionsJob < ApplicationJob
  def perform
    Session.expire_old
  end
end
