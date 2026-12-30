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
    click_on "Post"
    assert_text "Fence spec"

    within(".writing__body") do
      assert_selector "pre[data-language='ruby'][data-highlighted='true'] .token.keyword", text: "def"
      assert_selector "pre .token.comment", text: "# checked daily"
      assert_selector "table th", text: "Depth"
      assert_selector "table td", text: "36 in"
    end
    assert_empty browser_console_log.map(&:message).grep(/Content Security Policy|Refused to/i)
  end

  test "a code block an agent labels c++ or c# is coloured, and keeps its label when edited" do
    markdown = %w[ c++ c# ].map { |label| "```#{label}\nreturn 0; // done\n```" }.join("\n\n")
    comment = messages(:kickoff).comment(by: members(:person), body: Cairn::AgentApi::Shapes.html(markdown))
    sign_in members(:person)
    visit project_message_path(projects(:alpha), messages(:kickoff))
    %w[ c++ c# ].each { |label| assert_selector ".comment__body pre[data-language='#{label}'] .token.comment", text: "// done" }

    visit edit_project_comment_path(projects(:alpha), comment)
    type_in find("lexxy-editor"), " "
    click_on "Save"
    %w[ c++ c# ].each { |label| assert_selector ".comment__body pre[data-language='#{label}'] .token.comment", text: "// done" }
    assert_equal %w[ c++ c# ], MarkdownExport.from_html(comment.reload.body.body.to_html).scan(/```(\S+)/).flatten
  end

  test "Markdown shortcuts format as you type" do
    sign_in members(:person)
    visit project_card_path(projects(:alpha), cards(:frame_walls))
    within(".comment-form") do
      editor = find("lexxy-editor")
      type_in editor, "## Studs", :enter, "- sixteen inches", :enter
      assert_selector "lexxy-editor h2", text: "Studs"
      assert_selector "lexxy-editor ul li", text: "sixteen inches"
      click_on "Post"
    end
    assert_selector ".comment__body h2", text: "Studs"
    assert_selector ".comment__body ul li", text: "sixteen inches"
  end

  # What the editor writes a class on, made the way a person makes it. A class
  # missing from FormattedText::Scrubber::CLASSES is saved and then not drawn.
  test "nested lists, tables, code, images and files are drawn with the classes the editor saved" do
    sign_in members(:person)
    visit project_message_path(projects(:alpha), messages(:kickoff))

    assert_drawn_as_saved("a first item that is indented", "li.lexxy-nested-listitem") do |editor|
      type_in editor, "- ", :tab, "indented", :enter, [ :shift, :tab ], "outer"
    end
    assert_nested_list_unmarked
    assert_drawn_as_saved("an item indented twice", "li.lexxy-nested-listitem") do |editor|
      type_in editor, "1. outer", :enter, :tab, :tab, "indented twice"
    end
    assert_nested_list_unmarked
    assert_drawn_as_saved("a nested list whose parent is deleted", "li.lexxy-nested-listitem") do |editor|
      type_in editor, "- ab", :enter, :tab, "child", :up, :end, :backspace, :backspace, :backspace
    end
    assert_nested_list_unmarked
    assert_drawn_as_saved("a pasted list", "li.lexxy-nested-listitem") do |editor|
      paste_html editor, "<ul><li><ul><li>inner</li></ul></li><li>outer</li></ul>"
      assert_selector "lexxy-editor li", text: "outer"
    end
    assert_nested_list_unmarked

    assert_drawn_as_saved("a table", "figure.lexxy-content__table-wrapper", "th.lexxy-content__table-cell--header") do |editor|
      ready_content(editor).click
      find("lexxy-toolbar button[title='More options']").click
      find("lexxy-toolbar button[name='table']").click
      assert_selector "lexxy-editor table th"
      type_in editor, "Post"
    end
    assert_drawn_as_saved("a code block") { |editor| type_in editor, "```ruby", :enter, "puts 1" }
    assert_selector ".comment__body pre[data-language=ruby]", text: "puts 1"

    drawn = assert_drawn_as_saved("images side by side", "div.attachment-gallery", "div.attachment-gallery--2") do |editor|
      ready_content(editor).click
      attach_file(Array.new(2) { file_fixture("photo.png").to_s }) { find("lexxy-toolbar button[name='file']").click }
      assert_uploaded 2, editor: editor
    end
    assert_equal 2, drawn.count("figure.attachment--preview")
    drawn = assert_drawn_as_saved("files and a mention") do |editor|
      type_in editor, "For @sa"
      assert_selector ".lexxy-prompt-menu--visible [role=option]", count: 1, text: "Sam Teammate"
      type_in editor, :enter
      attach_file([ file_fixture("notes.txt").to_s, file_fixture("drawing.svg").to_s ]) { find("lexxy-toolbar button[name='file']").click }
      assert_uploaded 3, editor: editor
    end
    %w[ span.mention figure.attachment figure.attachment--file figcaption.attachment__caption a.attachment__name span.attachment__size ].each do |name|
      assert_includes drawn, name
    end

    # Classes added only when the text is drawn count too, not just saved ones.
    drawn = served_comment_bodies
    assert_equal 8, drawn.size
    assert_equal drawing_every_class { served_comment_bodies }, drawn, "a class was dropped from what Cairn wrote"
  end

  # Draws whatever class the text has.
  class EveryClass < FormattedText::Scrubber
    private
      def keep_known_classes(_node) = nil
  end

  private
    def drawing_every_class
      scrubber = ActionText::ContentHelper.scrubber
      ActionText::ContentHelper.scrubber = EveryClass.new
      yield
    ensure
      ActionText::ContentHelper.scrubber = scrubber
    end

    # As the server sends them, before the page's highlighter colours the code.
    def served_comment_bodies
      html = page.evaluate_async_script("fetch(location.href).then(answer => answer.text()).then(arguments[0])")
      Nokogiri::HTML5(html).css(".comment__body").map(&:inner_html)
    end

    # Posts a comment made by the block, checks that it was saved with these
    # classes and drawn with every class it was saved with, and returns the
    # classes drawn, each with its element: "li.lexxy-nested-listitem".
    def assert_drawn_as_saved(what, *expected)
      count = all(".comment__body").size
      saved = within(".comment-form") do
        editor = find("lexxy-editor")
        yield editor
        classes_in(editor_value(editor)).tap { click_on "Post" }
      end
      assert_selector ".comment__body", count: count + 1
      drawn = classes_in(all(".comment__body .lexxy-content").last.evaluate_script("this.innerHTML"))
      assert_empty expected - saved, "#{what}: not saved"
      assert_empty saved - drawn, "#{what}: saved and not drawn"
      assert_selector(".comment-form lexxy-editor") { |editor| editor_value(editor).empty? }
      drawn
    end

    def classes_in(html)
      Nokogiri::HTML5.fragment(html).css("[class]").flat_map { |node| node["class"].split.map { |name| "#{node.name}.#{name}" } }
    end

    # The item that only holds a list has no bullet or number of its own.
    def assert_nested_list_unmarked
      item = all(".comment__body").last.find("li.lexxy-nested-listitem")
      assert_equal "none", item.evaluate_script("getComputedStyle(this).listStyleType")
      assert_equal "0px", item.evaluate_script("getComputedStyle(this.querySelector('ul, ol')).marginBlockEnd")
    end

    def paste_html(editor, html)
      ready_content(editor).execute_script(<<~JS, html)
        const data = new DataTransfer()
        data.setData("text/html", arguments[0])
        this.focus()
        this.dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }))
      JS
    end
end
