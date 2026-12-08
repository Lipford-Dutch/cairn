require "application_system_test_case"

# The editor's richer text in the browser: a code block comes back coloured
# by the highlighter, a table as a table, and a Markdown shortcut turns into
# formatting, all under the page's Content-Security-Policy.
class FormattedTextTest < ApplicationSystemTestCase
  test "a code block and a table in a message render, the code highlighted" do
    sign_in members(:person)
    visit new_project_message_path(projects(:alpha))
    fill_in "Title", with: "Fence spec"
    find("lexxy-editor").execute_script("this.value = arguments[0]", <<~HTML)
      <p>The gate check:</p>
      <pre data-language="ruby">def gate_open?(latch)\n  latch.state == :open # checked daily\nend</pre>
      <table><tbody><tr><th>Post</th><th>Depth</th></tr><tr><td>Corner</td><td>36 in</td></tr></tbody></table>
    HTML
    click_on "Post message"
    assert_text "Fence spec"

    within(".writing__body") do
      assert_selector "pre[data-language='ruby'][data-highlighted='true'] .token.keyword", text: "def"
      assert_selector "pre .token.comment", text: "# checked daily"
      assert_selector "table th", text: "Depth"
      assert_selector "table td", text: "36 in"
    end
    assert_empty browser_console_log.map(&:message).grep(/Content Security Policy|Refused to/i)
  end

  test "Markdown shortcuts format as you type" do
    sign_in members(:person)
    visit project_card_path(projects(:alpha), cards(:frame_walls))
    within(".comment-form") do
      editor = find("lexxy-editor")
      type_in editor, "## Studs", :enter, "- sixteen inches", :enter
      assert_selector "lexxy-editor h2", text: "Studs"
      assert_selector "lexxy-editor ul li", text: "sixteen inches"
      click_on "Post comment"
    end
    assert_selector ".comment__body h2", text: "Studs"
    assert_selector ".comment__body ul li", text: "sixteen inches"
  end
end
