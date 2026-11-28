require "application_system_test_case"

class HomeTest < ApplicationSystemTestCase
  test "sign-in page shows the heading and a skip link" do
    visit root_path

    assert_selector "h1", text: "Sign in"
    assert_selector "a.skip-link[href='#main']", visible: :all, text: "Skip to content"
  end

  test "skip link is the first thing keyboard focus reaches" do
    sign_in members(:person)
    visit root_path
    find("body").send_keys(:tab)

    assert_equal "Skip to content", page.evaluate_script("document.activeElement.textContent").strip
    assert_selector "a.skip-link", visible: true
  end

  test "no horizontal scroll at phone width" do
    page.current_window.resize_to(360, 740)
    sign_in members(:owner)
    [ root_path, members_path, profile_path, new_project_path, project_path(projects(:alpha)),
      edit_project_path(projects(:alpha)), archived_projects_path, new_session_path ].each do |path|
      visit path
      overflow = page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
      assert_operator overflow, :<=, 0, "#{path} scrolls sideways"
    end
  end
end
