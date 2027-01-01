require "test_helper"

class ExcerptsHelperTest < ActionView::TestCase
  test "inserts spaces between block-level HTML tags so headings never squish into paragraphs" do
    html = "<h1>Cairn UI/UX Redesign Report</h1><p>Target app: cairn.example.com</p><ul><li>First</li><li>Second</li></ul>"
    rich_text = ActionText::RichText.new(body: html)

    assert_equal "Cairn UI/UX Redesign Report Target app: cairn.example.com • First • Second",
      ExcerptsHelper.plain_text(rich_text)
    assert_equal "Cairn UI/UX Redesign Report Target app: cairn.example.com • First • Second",
      plain_excerpt(rich_text, length: 140)
  end

  test "truncates long rich text cleanly and returns nil for blank input" do
    rich_text = ActionText::RichText.new(body: "<h2>Heading</h2><p>#{"word " * 40}</p>")

    excerpt = plain_excerpt(rich_text, length: 40)
    assert_operator excerpt.length, :<=, 40
    assert_match(/\AHeading word /, excerpt)
    assert_nil plain_excerpt(nil)
    assert_nil plain_excerpt(ActionText::RichText.new(body: ""))
  end

  test "handles plain HTML strings and line breaks" do
    assert_equal "Line one Line two", ExcerptsHelper.plain_text("<p>Line one<br>Line two</p>")
    assert_equal "Plain text", ExcerptsHelper.plain_text("  Plain   text  ")
  end
end
