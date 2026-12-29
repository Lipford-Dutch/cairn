require "test_helper"

class SessionTest < ActiveSupport::TestCase
  setup { @session = members(:person).sessions.create! }

  test "a session lasts thirty days from its last use" do
    travel 29.days
    assert_equal @session, Session.resume(@session.token)

    travel 29.days
    assert_equal @session, Session.resume(@session.token), "the use above moved its expiry on"

    travel 31.days
    assert_nil Session.resume(@session.token)
  end

  test "a use moves the expiry on at most once an hour" do
    assert_not Session.resume(@session.token).refreshed?
    travel 61.minutes
    resumed = Session.resume(@session.token)
    assert resumed.refreshed?
    assert_in_delta 30.days.from_now, resumed.expires_at, 1
  end

  test "a number reused after a restore is no one else's session" do
    old = Session.create!(member: members(:other))
    cookie = old.token
    old.destroy
    taken = Session.create!(id: old.id, member: members(:owner))
    assert_nil Session.resume(cookie)
    assert_nil Session.resume(taken.id), "a number never names a session"
  end

  test "a session without a token is not found, by its number or by nothing" do
    @session.update_column(:token, nil)
    assert_nil Session.resume(@session.id)
    assert_nil Session.resume(@session.id.to_s)
    assert_nil Session.resume(nil)
  end

  test "nothing is found for no token" do
    assert_nil Session.resume(nil)
    assert_nil Session.resume("")
  end

  test "expired sessions are removed, live ones kept" do
    old = members(:other).sessions.create!(updated_at: 31.days.ago)
    ExpireSessionsJob.perform_now
    assert_not Session.exists?(old.id)
    assert Session.exists?(@session.id)
  end

  test "a browser's session is the one its cairn_session_id cookie names, and no other cookie" do
    assert_equal @session, Session.from_cookies(jar(cairn_session_id: @session.token))
    assert_nil Session.from_cookies(jar(session_id: @session.token))
    assert_nil Session.from_cookies(jar)
  end

  test "an unsigned or tampered cookie finds nothing" do
    request = ActionDispatch::TestRequest.create
    request.cookie_jar[:cairn_session_id] = @session.token
    assert_nil Session.from_cookies(request.cookie_jar)
  end

  private
    def jar(values = {})
      ActionDispatch::TestRequest.create.cookie_jar.tap do |cookies|
        values.each { |name, value| cookies.signed[name] = value }
      end
    end
end
