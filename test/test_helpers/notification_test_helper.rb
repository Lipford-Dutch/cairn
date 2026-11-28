require_relative "fake_push_service"
require_relative "fake_smtp_server"

# Notifications in tests (M10): a device with push on for a member, pointed
# at a local FakePushService, and email pointed at a local FakeSmtpServer.
module NotificationTestHelper
  # Registers a browser from the fake push service as one of member's devices.
  def turn_on_push(member, browser)
    PushSubscription.register(session: member.sessions.create!, endpoint: browser.endpoint,
      p256dh: browser.p256dh, auth: browser.auth, user_agent: "Mozilla/5.0 (Linux; Android 15) Chrome/140.0 Mobile Safari/537.36")
      .tap { |subscription| assert subscription.persisted?, subscription.errors.full_messages.to_sentence }
  end

  # Runs the block with these environment variables set, then puts them back.
  def with_env(vars)
    saved = vars.keys.to_h { |name| [ name, ENV[name] ] }
    vars.each { |name, value| ENV[name] = value }
    yield
  ensure
    saved.each { |name, value| ENV[name] = value }
  end

  # The decoded JSON of each push a browser received.
  def pushes_to(service, name, browser)
    service.requests_to(name).map { |request| JSON.parse(browser.read(request)) }
  end
end
