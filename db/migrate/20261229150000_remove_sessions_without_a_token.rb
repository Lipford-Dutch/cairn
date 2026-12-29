# Sessions from before 0.6.0 have no token, and only a token opens a session now
# (Session.resume). Their browsers are asked to sign in again. Their push
# subscriptions end with them, as at any sign-out.
class RemoveSessionsWithoutAToken < ActiveRecord::Migration[8.1]
  def up
    execute "DELETE FROM push_subscriptions WHERE session_id IN (SELECT id FROM sessions WHERE token IS NULL)"
    execute "DELETE FROM sessions WHERE token IS NULL"
  end

  # The version before this one reads what is left as it is.
  def down
  end
end
