require "test_helper"

# Live updates connect with the same signed session cookie as pages.
class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  setup do
    @member = members(:person)
    @session = @member.sessions.create!
  end

  test "connects with cairn_session_id" do
    cookies.signed[:cairn_session_id] = @session.token
    connect
    assert_equal @member, connection.current_member
  end

  test "a session_id cookie does not connect" do
    cookies.signed[:session_id] = @session.token
    assert_reject_connection { connect }
  end

  test "a cookie that holds a session's number does not connect" do
    @session.update_column(:token, nil)
    cookies.signed[:cairn_session_id] = @session.id
    assert_reject_connection { connect }
  end

  test "an ended, forged or missing session is refused" do
    assert_reject_connection { connect }

    @session.destroy
    cookies.signed[:cairn_session_id] = @session.token
    assert_reject_connection { connect }

    cookies[:cairn_session_id] = members(:other).sessions.create!.id.to_s
    assert_reject_connection { connect }
  end

  test "a session that ran out is refused" do
    cookies.signed[:cairn_session_id] = @session.token
    travel Session::LIFETIME + 1.day
    assert_reject_connection { connect }
  end
end
