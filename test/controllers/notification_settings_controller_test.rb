require "test_helper"

# The notification settings page (M10): devices, choices per kind and a test.
class NotificationSettingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    sign_in_as @pat
    @browser = FakePushService::Browser.new("https://push.example.test/pat-phone")
  end

  def subscribe(browser = @browser, headers: {})
    post notification_devices_path, as: :json, headers: headers,
      params: { endpoint: browser.endpoint, keys: { p256dh: browser.p256dh, auth: browser.auth } }
  end

  test "the page shows this install's public key, the devices and the choices" do
    get notification_settings_path
    assert_response :success
    assert_select "[data-controller=push][data-push-key-value=?]", Cairn::Vapid.public_key
    assert_select "#devices", text: "No device gets push yet."
    assert_select "#email-off"
    assert_select "input[type=checkbox][checked]", 12, "push and email on for every kind by default"
    assert_select "th", text: "A new message is posted"
  end

  test "with damaged push keys the page says push is off, and a push is dropped, not retried" do
    subscribe
    device = @pat.push_subscriptions.sole
    Dir.mktmpdir do |dir|
      with_env("CAIRN_DATA" => dir) do
        File.write(File.join(dir, "vapid.json"), "{not json")
        get notification_settings_path
        assert_response :success
        assert_select "#push-off", text: /push keys cannot be read/
        assert_select "[data-controller=push]", 0

        assert_nothing_raised { PushJob.perform_now(device, "{}") }
        assert_no_enqueued_jobs only: PushJob
      end
    end
  end

  test "turning push on for a device lists it, named from its browser" do
    subscribe(headers: { "User-Agent" => "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Version/18.0 Mobile/15E148 Safari/604.1" })
    assert_response :created
    device = @pat.push_subscriptions.sole
    assert_equal [ "Safari on iPhone", Current.session ], [ device.device_name, device.session ]

    get notification_settings_path
    assert_select "#devices .device__name", text: "Safari on iPhone"
  end

  test "an endpoint that is not https or keys that are not keys are refused" do
    post notification_devices_path, as: :json, params: { endpoint: "ftp://push.example.test/x", keys: { p256dh: @browser.p256dh, auth: @browser.auth } }
    assert_response :unprocessable_entity
    post notification_devices_path, as: :json, params: { endpoint: @browser.endpoint, keys: { p256dh: "short", auth: @browser.auth } }
    assert_response :unprocessable_entity
    assert_equal 0, PushSubscription.count
  end

  test "the same browser turning push on under someone else moves to them" do
    subscribe
    sign_in_as members(:teammate)
    subscribe
    assert_equal [ members(:teammate) ], PushSubscription.all.map(&:member)
  end

  test "you remove your own devices and cannot find anyone else's" do
    subscribe
    device = @pat.push_subscriptions.sole
    sign_in_as members(:teammate)
    delete notification_device_path(device)
    assert_response :not_found
    assert PushSubscription.exists?(device.id)

    sign_in_as @pat
    delete notification_device_path(device)
    assert_redirected_to notification_settings_path
    assert_not PushSubscription.exists?(device.id)
  end

  test "choosing push, email or neither for each kind" do
    patch notification_settings_path, params: { preferences: {
      assigned: { push: "1", email: "0" }, mentioned: { push: "0", email: "0" }, commented: { push: "0", email: "1" },
      work: { push: "0", email: "0" } } }
    assert_redirected_to notification_settings_path
    assert_equal [ [ "assigned", true, false ], [ "check_in", false, false ], [ "commented", false, true ], [ "mentioned", false, false ], [ "posted", false, false ], [ "work", false, false ] ],
      @pat.notification_preferences.order(:kind).pluck(:kind, :push, :email)

    get notification_settings_path
    assert_select "input[type=checkbox][checked]", 2
  end

  test "send a test" do
    subscribe
    assert_enqueued_jobs 1, only: PushJob do
      post notification_test_path
    end
    assert_redirected_to notification_settings_path
    follow_redirect!
    assert_select ".flash", text: "Sent a push to 1 device."
  end

  test "signed out, the settings are not reachable" do
    sign_out
    get notification_settings_path
    assert_redirected_to new_session_path
    post notification_devices_path, as: :json, params: { endpoint: @browser.endpoint }
    assert_response :redirect
  end
end
