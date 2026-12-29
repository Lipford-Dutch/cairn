module SessionTestHelper
  def sign_in_as(member)
    Current.session = member.sessions.create!

    ActionDispatch::TestRequest.create.cookie_jar.tap do |cookie_jar|
      cookie_jar.signed[:cairn_session_id] = Current.session.token
      cookies["cairn_session_id"] = cookie_jar[:cairn_session_id]
    end
  end

  # A signed cookie the way Cairn writes one.
  def set_signed_cookie(name, value)
    ActionDispatch::TestRequest.create.cookie_jar.tap do |cookie_jar|
      cookie_jar.signed[name] = value
      cookies[name.to_s] = cookie_jar[name]
    end
  end

  def sign_out
    Current.session&.destroy!
    cookies.delete("cairn_session_id")
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) do
  include SessionTestHelper
end
