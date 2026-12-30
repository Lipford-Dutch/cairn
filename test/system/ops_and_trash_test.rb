require "application_system_test_case"

class OpsAndTrashTest < ApplicationSystemTestCase
  test "global keyboard shortcuts open cheatsheet with ? and navigate with g chords" do
    sign_in members(:owner)
    visit projects_path
    assert_selector "h1", text: "Projects"

    # Pressing ? opens the shortcuts dialog.
    find("body").send_keys("?")
    assert_selector "dialog#keyboard-shortcuts-dialog[open]"
    assert_text "Keyboard shortcuts"
    assert_text "Command palette"

    # Escape closes it.
    find("body").send_keys(:escape)
    assert_no_selector "dialog#keyboard-shortcuts-dialog[open]"

    # The dock's keyboard button opens it too.
    find(".dock button[aria-label='Keyboard shortcuts']").click
    assert_selector "dialog#keyboard-shortcuts-dialog[open]"
    find("body").send_keys(:escape)
    assert_no_selector "dialog#keyboard-shortcuts-dialog[open]"

    # Pressing ? inside an input does NOT open the dialog.
    visit new_project_path
    fill_in "Name", with: "What?"
    assert_no_selector "dialog#keyboard-shortcuts-dialog[open]"
    find("h1").click

    # g then n navigates to Next (/next).
    find("body").send_keys("g", "n")
    assert_current_path overview_path

    # g then c navigates to Calendar (/calendar).
    find("body").send_keys("g", "c")
    assert_current_path calendar_path
  end

  test "owner accesses Admin dashboard from Account menu and sees nightly backup status" do
    Dir.mktmpdir("cairn-sys-nightly") do |data|
      old_data = ENV["CAIRN_DATA"]
      ENV["CAIRN_DATA"] = data
      begin
        sign_in members(:owner)
        visit projects_path

        open_menu "Account"
        click_on "Admin"
        assert_current_path admin_path
        assert_selector "h1", text: "Admin"
        assert_text "System and storage"
        assert_text "Search index (FTS5)"
        assert_text "Last nightly backup"
        assert_text "Not run yet"
        assert_button "Download backup", count: 1
        within("section[aria-labelledby='ops-backups-heading']") { assert_button "Download backup" }

        NightlyBackupJob.perform_now
        visit admin_path
        assert_no_text "Not run yet"
        assert_text "1 backup (keeps last 14)"
      ensure
        ENV["CAIRN_DATA"] = old_data
      end
    end
  end

  test "the installed service worker caches an offline page with a retry link" do
    sign_in members(:person)
    visit notification_settings_path
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, "service worker has not claimed the page" unless page.evaluate_script("!!navigator.serviceWorker.controller")
    end

    # Chrome's offline emulation can leave the worker online. Run its fetch
    # handler with a failed request against the real cache it just installed.
    html = page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      const handlers = {}
      const self = { addEventListener: (name, handler) => handlers[name] = handler }
      const fetch = () => Promise.reject(new TypeError("Offline"))
      #{Rails.root.join("app/views/pwa/service-worker.js").read}
      handlers.fetch({
        request: { mode: "navigate" },
        respondWith: result => result.then(response => response?.text()).then(done, () => done(null))
      })
    JS
    assert html, "the service worker did not cache the offline page"
    offline = Capybara.string(html)
    assert offline.has_selector?("h1", text: "You're offline")
    assert offline.has_text?("Cairn could not reach the server")
    assert offline.has_link?("Try again")
  end

  test "a push opens its item when tapped and stays on Cairn for an external path" do
    visit new_session_path
    paths = page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      const handlers = {}
      const self = {
        location,
        addEventListener: (name, handler) => handlers[name] = handler,
        registration: { showNotification: async (title, options) => options },
        clients: { matchAll: async () => [], openWindow: url => new URL(url).href }
      }
      #{Rails.root.join("app/views/pwa/service-worker.js").read}
      async function tap(path) {
        let pending
        const waitUntil = promise => pending = promise
        handlers.push({ data: { json: () => ({ path }) }, waitUntil })
        handlers.notificationclick({ notification: { ...await pending, close() {} }, waitUntil })
        return pending
      }
      Promise.all([tap("/projects"), tap("https://example.org/outside")]).then(done, () => done(null))
    JS
    assert_equal [ page.current_url.sub(new_session_path, projects_path), page.current_url.sub(new_session_path, "/") ], paths
  end

  test "member moves a card to trash and restores it from the Trash Bin" do
    sign_in members(:person)
    alpha = projects(:alpha)
    card = cards(:frame_walls)

    visit project_card_path(alpha, card)
    open_menu
    accept_question("Move this card to trash? It can be restored for 30 days.") do
      click_on "Move to trash"
    end
    assert_current_path project_board_path(alpha, card.board)
    assert_no_text "Frame the walls"

    visit project_trash_path(alpha)
    assert_text "Frame the walls"
    click_on "Restore"
    assert_text "Trash is empty."

    visit project_board_path(alpha, card.board)
    assert_text "Frame the walls"
  end
end
