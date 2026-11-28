require "test_helper"

class SessionTest < ActiveSupport::TestCase
  setup { @session = members(:person).sessions.create! }

  test "a session lasts thirty days from its last use" do
    travel 29.days
    assert_equal @session, Session.resume(@session.id)

    travel 29.days
    assert_equal @session, Session.resume(@session.id), "the use above moved its expiry on"

    travel 31.days
    assert_nil Session.resume(@session.id)
  end

  test "a use moves the expiry on at most once an hour" do
    assert_not Session.resume(@session.id).refreshed?
    travel 61.minutes
    resumed = Session.resume(@session.id)
    assert resumed.refreshed?
    assert_in_delta 30.days.from_now, resumed.expires_at, 1
  end

  test "nothing is found for no id" do
    assert_nil Session.resume(nil)
    assert_nil Session.resume("")
  end

  test "expired sessions are removed, live ones kept" do
    old = members(:other).sessions.create!(updated_at: 31.days.ago)
    ExpireSessionsJob.perform_now
    assert_not Session.exists?(old.id)
    assert Session.exists?(@session.id)
  end
end
