require "application_system_test_case"

# Push on a device, in a real browser (M10). The browser's own push service
# is stood in for (PushManager answers with a subscription on the local fake
# push service), so no test reaches Google, Mozilla or Apple; Cairn's service
# worker, its page script, the policy and the sending are all real.
class NotificationsTest < ApplicationSystemTestCase
  setup do
    @push = FakePushService.start
    @browser = @push.browser("this-browser")
    subscription = { endpoint: @browser.endpoint, expirationTime: nil, keys: { p256dh: @browser.p256dh, auth: @browser.auth } }
    @stub = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)["identifier"]
      (() => {
        const subscription = #{subscription.to_json}
        // Each registration has its own subscription, even for the same script.
        const key = async (manager) => {
          const registrations = await navigator.serviceWorker.getRegistrations()
          const registration = registrations.find(r => r.pushManager === manager)
          return `fake-push:${subscription.endpoint}:${registration.scope}`
        }
        const wrap = (json) => json && { endpoint: json.endpoint, toJSON: () => json }
        PushManager.prototype.getSubscription = async function () {
          return wrap(JSON.parse(sessionStorage.getItem(await key(this))))
        }
        PushManager.prototype.subscribe = async function (options) {
          if (options.applicationServerKey.byteLength !== 65) throw new Error("not a P-256 key")
          sessionStorage.setItem(await key(this), JSON.stringify(subscription))
          return wrap(subscription)
        }
        Notification.requestPermission = async () => "granted"
      })()
    JS
  end

  teardown do
    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: @stub)
    @push.stop
  end

  def csp_refusals
    browser_console_log.map(&:message).grep(/Content Security Policy|Refused to/i)
  end

  def turn_on_push
    assert_text "Push is off for this device."
    assert_button "Turn on push for this device", disabled: false
    click_on "Turn on push for this device"
    assert_text "Push is on for this device."
    assert_selector "#devices .device", count: 1
    assert_equal 1, PushSubscription.where(endpoint: @browser.endpoint).count
  end

  test "turn push on for this device, send a test, and remove the device" do
    browser_console_log # start from an empty log
    # The device is named for the machine the browser runs on.
    device = RbConfig::CONFIG["host_os"].include?("darwin") ? "Chrome on Mac" : "Chrome on Linux"
    sign_in members(:person)
    open_menu "Account"
    click_on "Profile"
    click_on "Notifications"
    turn_on_push
    assert_no_button "Turn on push for this device", disabled: :all
    assert_selector ".device.device--this .device__name", text: device
    assert page.evaluate_async_script(<<~JS), "Cairn's service worker is registered at the root"
      const done = arguments[arguments.length - 1]
      navigator.serviceWorker.getRegistration("/").then((r) => done(!!r && r.active?.scriptURL.endsWith("/service-worker.js")))
    JS

    click_on "Send a test"
    assert_text "Sent a push to 1 device."
    perform_enqueued_jobs
    assert_equal "Test notification. Push works on this device.", JSON.parse(@browser.read(@push.requests_to("this-browser").sole))["body"]

    click_on "Remove #{device}"
    assert_text "That device no longer gets push."
    assert_text "No device gets push yet."
    assert_equal [], csp_refusals
  end

  test "Back after another tab removes the device lets this tab turn push on again" do
    sign_in members(:person)
    visit notification_settings_path
    turn_on_push
    click_on "Your profile"
    assert_selector "#name-form"

    within_window open_new_window do
      visit notification_settings_path
      find("#devices button").click
      assert_text "That device no longer gets push."
    end
    page.go_back
    assert_text "No device gets push yet."
    turn_on_push
  end

  test "a browser restoring the page after permission changes checks again" do
    sign_in members(:person)
    visit profile_path
    page.execute_script('Object.defineProperty(Notification, "permission", { value: "denied", configurable: true })')
    click_on "Notifications"
    assert_text "Notifications are blocked for Cairn in this browser's settings."

    # A browser restoring a frozen document fires pageshow without reconnecting Stimulus.
    page.execute_script(<<~JS)
      Object.defineProperty(Notification, "permission", { value: "granted" })
      window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }))
    JS
    turn_on_push
  end

  def go_back_while_subscribing
    sign_in members(:person)
    visit notification_settings_path
    assert_text "Push is off for this device."
    uncheck "preferences_mentioned_email"
    uncheck "preferences_mentioned_push"
    page.execute_script(<<~JS)
      const subscribe = PushManager.prototype.subscribe
      PushManager.prototype.subscribe = async function (options) {
        PushManager.prototype.subscribe = subscribe
        document.body.dataset.subscribing = "yes"
        await new Promise(resolve => window.finishSubscription = resolve)
        return subscribe.call(this, options)
      }
    JS
    click_on "Turn on push for this device"
    assert_selector "body[data-subscribing=yes]"
    click_on "Your profile"
    assert_selector "#name-form"
    page.go_back
    assert_text "Push is off for this device."
    assert_button "Turn on push for this device", disabled: false
  end

  test "Back after leaving a pending subscription offers an enabled button" do
    go_back_while_subscribing
    turn_on_push
  end

  test "a subscription finishing after Back updates this device without a second click" do
    go_back_while_subscribing
    assert_text "No device gets push yet."
    page.execute_script("window.finishSubscription()")

    assert_text "Push is on for this device."
    assert_selector "#devices .device", count: 1
    assert_selector "#devices .device--this[data-endpoint='#{@browser.endpoint}']"
    assert_equal @browser.endpoint, members(:person).push_subscriptions.sole.endpoint
    assert_no_button "Turn on push for this device", disabled: :all
    assert_unsaved_preferences
  end

  test "Back from Profile keeps unsaved preferences while refreshing devices" do
    sign_in members(:person)
    visit notification_settings_path
    turn_on_push
    uncheck "preferences_mentioned_email"
    uncheck "preferences_mentioned_push"
    click_on "Your profile"
    assert_selector "#name-form"
    members(:person).push_subscriptions.sole.destroy!

    page.go_back
    assert_text "No device gets push yet."
    assert_text "Push is off for this device."
    assert_unsaved_preferences
    turn_on_push
    assert_unsaved_preferences
  end

  test "Back to a frozen page keeps unsaved preferences while refreshing permission" do
    sign_in members(:person)
    visit profile_path
    page.execute_script('Object.defineProperty(Notification, "permission", { value: "denied", configurable: true })')
    click_on "Notifications"
    assert_text "Notifications are blocked for Cairn in this browser's settings."
    uncheck "preferences_mentioned_email"
    uncheck "preferences_mentioned_push"

    # ChromeDriver normally disables the back/forward cache. Resume the document as Chrome would.
    page.execute_script(<<~JS)
      Object.defineProperty(Notification, "permission", { value: "granted" })
      window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }))
    JS
    assert_text "Push is off for this device."
    assert_unsaved_preferences
  end

  def assert_unsaved_preferences
    assert_unchecked_field "preferences_mentioned_email"
    assert_unchecked_field "preferences_mentioned_push"
    saved = members(:person).reload.notification_preference("mentioned")
    assert saved.email
    assert saved.push
  end

  test "a worker stuck waiting to activate reports failure and allows a fresh check" do
    sign_in members(:person)
    visit profile_path
    page.execute_script(<<~JS)
      const waiting = Object.assign(new EventTarget(), {
        state: "installed", scriptURL: location.origin + "/service-worker.js"
      })
      const previous = { scriptURL: location.origin + "/old-worker.js" }
      navigator.serviceWorker.getRegistration = async () => ({ active: previous })
      navigator.serviceWorker.register = async () => ({ active: previous, waiting })
      // Advance only the activation deadline.
      const schedule = window.setTimeout
      window.setTimeout = (fn, ms, ...args) => schedule(fn, ms === 15000 ? 0 : ms, ...args)
    JS
    click_on "Notifications"
    assert_text "This browser cannot get push: Cairn's service worker did not start."
    assert_no_button "Turn on push for this device", disabled: :all
    page.refresh
    turn_on_push
  end

  test "a browser blocking notifications does not offer to turn on push" do
    sign_in members(:person)
    visit profile_path
    page.execute_script('Object.defineProperty(Notification, "permission", { value: "denied" })')
    click_on "Notifications"
    assert_text "Notifications are blocked for Cairn in this browser's settings."
    assert_no_button "Turn on push for this device", disabled: :all
  end

  test "blocking push at the permission prompt hides the button" do
    sign_in members(:person)
    visit notification_settings_path
    assert_text "Push is off for this device."
    page.execute_script('Notification.requestPermission = async () => "denied"')
    click_on "Turn on push for this device"
    assert_text "Notifications were not allowed, so push stays off."
    assert_no_button "Turn on push for this device", disabled: :all
  end

  test "turning on push uses the root worker even when another worker controls Settings" do
    sign_in members(:person)
    visit notification_settings_path
    assert_text "Push is off for this device."
    assert page.evaluate_async_script(<<~JS), "the Settings worker took control"
      const done = arguments[0]
      navigator.serviceWorker.register("/service-worker.js", { scope: "/settings/" }).then(r => {
        const check = () => {
          if (r.active && r.active === navigator.serviceWorker.controller) {
            navigator.serviceWorker.removeEventListener("controllerchange", check)
            done(true)
          }
        }
        navigator.serviceWorker.addEventListener("controllerchange", check)
        check()
      }, () => done(false))
    JS
    page.refresh
    assert_text "Push is off for this device."
    assert_equal "/settings/", page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      navigator.serviceWorker.ready.then(r => done(new URL(r.scope).pathname))
    JS

    click_on "Turn on push for this device"
    assert_text "Push is on for this device."
    assert page.evaluate_async_script(<<~JS), "the root worker has the subscription"
      const done = arguments[0]
      navigator.serviceWorker.getRegistration("/").then(r => r.pushManager.getSubscription()).then(s => done(!!s))
    JS
  ensure
    page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      navigator.serviceWorker.getRegistration("/settings/").then(r => {
        if (r?.scope === location.origin + "/settings/") return r.unregister()
      }).then(() => done(true))
    JS
  end

  test "returning to Notifications checks push even if registering again would stall" do
    sign_in members(:person)
    visit notification_settings_path
    assert_text "Push is off for this device."
    assert page.evaluate_async_script(<<~JS), "Cairn's root worker is active before returning"
      const done = arguments[0]
      navigator.serviceWorker.getRegistration("/").then(r => {
        done(r?.active?.scriptURL === location.origin + "/service-worker.js" && r.active.state === "activated")
      })
    JS

    # Keep the real worker. Only a second registration would hang in Chrome.
    visit profile_path
    page.execute_script("navigator.serviceWorker.register = () => new Promise(() => {})")
    click_on "Notifications"
    assert_text "Push is off for this device."
  end

  test "choose what you hear about" do
    sign_in members(:person)
    visit notification_settings_path
    uncheck "preferences_mentioned_email"
    uncheck "preferences_mentioned_push"
    click_on "Save"
    assert_text "Your choices are saved."
    assert_no_checked_field "preferences_mentioned_push"
    assert_checked_field "preferences_assigned_push"
  end

  # The service worker run against stand-ins for the browser's, so the push
  # and tap handlers are exercised without a real push.
  test "a push shows a notification, and tapping it opens the item" do
    page.driver.browser.navigate.to("about:blank")
    result = page.evaluate_async_script(<<~JS, File.read(Rails.root.join("app/views/pwa/service-worker.js")))
      const [source, done] = [arguments[0], arguments[arguments.length - 1]]
      const listeners = {}, shown = [], opened = [], focused = []
      const windows = [{ url: "https://cairn.test/projects/1/cards/9", focus: async () => focused.push("card 9") }]
      const self = {
        location: { origin: "https://cairn.test" },
        addEventListener: (type, handler) => { listeners[type] = handler },
        registration: { showNotification: async (title, options) => { shown.push({ title, ...options }) } },
        clients: { matchAll: async () => windows, openWindow: async (url) => { opened.push(url) } }
      }
      new Function("self", source)(self)
      const fire = async (type, event) => {
        let waiting = Promise.resolve()
        listeners[type]({ ...event, waitUntil: (promise) => { waiting = promise } })
        await waiting
      }
      const tap = (path) => fire("notificationclick", { notification: { close() {}, data: { path } } })
      ;(async () => {
        await fire("push", { data: { json: () => ({ title: "Pour the footing", body: "Pat assigned this card to you", path: "/projects/1/cards/2", tag: "/projects/1/cards/2" }) } })
        await tap("/projects/1/cards/2#comment_3")
        await tap("/projects/1/cards/9")
        await tap("https://elsewhere.test/phish")
        done({ shown, opened, focused })
      })()
    JS

    assert_equal [ { "title" => "Pour the footing", "body" => "Pat assigned this card to you", "tag" => "/projects/1/cards/2",
      "icon" => "/icon.png", "badge" => "/icon.png", "data" => { "path" => "/projects/1/cards/2" } } ], result["shown"]
    assert_equal [ "https://cairn.test/projects/1/cards/2#comment_3", "https://cairn.test/" ], result["opened"], "a link elsewhere opens Cairn instead"
    assert_equal [ "card 9" ], result["focused"], "a window already on the item is brought forward"
  end
end
