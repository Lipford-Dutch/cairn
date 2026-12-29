require "application_system_test_case"

# The desktop app's own page (desktop/ui/index.html), with a stand-in for the
# app behind it.
class DesktopLauncherTest < ApplicationSystemTestCase
  PAGE = Rails.root.join("desktop/ui/index.html")
  SERVER = { id: "r1", name: "Team", mode: "remote", url: "https://cairn.example.com" }.freeze
  STATE = { profiles: [ { id: "local", name: "Local Workspace", mode: "local" }, SERVER ], active_profile_id: "local",
    active_profile: { id: "local", name: "Local Workspace", mode: "local" } }.freeze

  teardown do
    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: @script) if @script
    visit "about:blank"
  end

  test "a server that cannot be removed says why, beside the list" do
    open_launcher <<~JS
      if (command === "remove_remote_profile") return window.removable ? Promise.resolve(#{STATE.merge(profiles: STATE[:profiles].first(1)).to_json}) : Promise.reject("The profile file could not be saved.");
    JS
    click_button "Switch Server"
    click_button "Remove"
    assert_selector ".form-error", text: "The profile file could not be saved."
    assert_text "https://cairn.example.com"

    execute_script "window.removable = true"
    click_button "Remove"
    assert_no_text "https://cairn.example.com"
    assert_no_selector ".form-error"
  end

  private
    # Opens the page with window.__TAURI__ answering commands: the script
    # given first, then the state for everything else.
    def open_launcher(script)
      @script = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)["identifier"]
        window.__TAURI__ = { core: { invoke: function (command) {
          #{script}
          return Promise.resolve(#{STATE.to_json});
        } } };
      JS
      visit "file://#{PAGE}"
    end
end
