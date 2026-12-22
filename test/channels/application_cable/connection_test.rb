require "test_helper"

# Live updates connect with the same signed session cookie as pages:
# cairn_session_id, or, for one release, the old session_id.
class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  setup do
    @member = members(:person)
    @session = @member.sessions.create!
  end

  test "connects with cairn_session_id" do
    cookies.signed[:cairn_session_id] = @session.cookie_value
    connect
    assert_equal @member, connection.current_member
  end

  test "connects with an old session_id when cairn_session_id is not sent" do
    cookies.signed[:session_id] = @session.cookie_value
    connect
    assert_equal @member, connection.current_member
  end

  test "cairn_session_id comes first" do
    cookies.signed[:cairn_session_id] = @session.cookie_value
    cookies.signed[:session_id] = members(:other).sessions.create!.cookie_value
    connect
    assert_equal @member, connection.current_member

    @session.destroy
    assert_reject_connection { connect }
  end

  test "an ended, forged or missing session is refused" do
    assert_reject_connection { connect }

    @session.destroy
    cookies.signed[:cairn_session_id] = @session.cookie_value
    assert_reject_connection { connect }

    cookies[:cairn_session_id] = members(:other).sessions.create!.id.to_s
    assert_reject_connection { connect }
  end

  test "a session that ran out is refused" do
    cookies.signed[:cairn_session_id] = @session.cookie_value
    travel Session::LIFETIME + 1.day
    assert_reject_connection { connect }
  end
end
