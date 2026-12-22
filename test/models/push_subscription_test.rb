require "test_helper"

# Push goes only to public https addresses: a browser's endpoint is typed by
# whoever signs in, and Cairn posts to it from inside its own network.
class PushSubscriptionTest < ActiveSupport::TestCase
  setup do
    Rails.configuration.x.push_insecure_endpoints = false
    @session = members(:person).sessions.create!
    @service = FakePushService.start
  end

  teardown do
    Rails.configuration.x.push_insecure_endpoints = true
    @service.stop
  end

  def register(endpoint)
    browser = FakePushService::Browser.new(endpoint)
    PushSubscription.register(session: @session, endpoint: endpoint, p256dh: browser.p256dh, auth: browser.auth)
  end

  test "an endpoint on this machine or a private network is refused" do
    [ "https://169.254.169.254/latest/meta-data/", "https://127.0.0.1/push", "https://localhost/push", "https://10.0.0.5/push",
      "https://192.168.1.1/push", "https://[::1]/push", "https://2130706433/push", "https://metadata.google.internal/push",
      "https://user:pass@push.example.com/x", "http://push.example.com/x", "not a url" ].each do |endpoint|
      subscription = register(endpoint)
      assert_not subscription.persisted?, endpoint
      assert subscription.errors.key?(:endpoint), endpoint
    end
  end

  test "a push service's endpoint is taken" do
    assert register("https://fcm.googleapis.com/fcm/send/abc").persisted?
  end

  test "delivery connects to the address that was checked, by no proxy and with no second try" do
    subscription = register("https://push.example.com:#{@service.port}/push/pat")
    made = nil
    new_http = Net::HTTP.method(:new)
    intercept(Webhook::Address, :resolve!, ->(host) { host == "push.example.com" ? [ "127.0.0.1" ] : flunk(host) }) do
      intercept(Net::HTTP, :new, lambda { |*args|
        assert_equal [ "push.example.com", @service.port, nil ], args
        made = new_http.call(*args)
        # The fake service speaks plain HTTP.
        made.define_singleton_method(:use_ssl=) { |_ssl| }
        made
      }) { assert_equal :sent, subscription.deliver("{}") }
    end
    assert_equal 1, @service.requests_to("pat").size
    assert_equal "127.0.0.1", made.ipaddr
    assert_equal 0, made.max_retries
    assert_not made.proxy?
  end

  test "when one address of the push service cannot be reached the next is tried" do
    subscription = register("https://push.example.com:#{@service.port}/push/pat")
    new_http = Net::HTTP.method(:new)
    intercept(Webhook::Address, :resolve!, ->(_host) { [ "::1", "127.0.0.1" ] }) do
      intercept(Net::HTTP, :new, ->(*args) { new_http.call(*args).tap { |http| http.define_singleton_method(:use_ssl=) { |_ssl| } } }) do
        assert_equal :sent, subscription.deliver("{}")
      end
    end
    assert_equal 1, @service.requests_to("pat").size
  end

  test "a name that resolves to a private address is not delivered to" do
    subscription = register("https://push.example.com:#{@service.port}/push/pat")
    intercept(Resolv, :getaddresses, ->(_host) { [ "127.0.0.1" ] }) do
      assert_equal :refused, subscription.deliver("{}")
    end
    assert_empty @service.requests
    assert PushSubscription.exists?(subscription.id)
  end

  private
    # Replaces a class method while the block runs.
    def intercept(target, name, replacement)
      original = target.method(name)
      target.define_singleton_method(name) { |*args| replacement.call(*args) }
      yield
    ensure
      target.define_singleton_method(name, original)
    end
end
