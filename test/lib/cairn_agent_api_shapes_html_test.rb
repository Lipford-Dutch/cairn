require "test_helper"

class CairnAgentApiShapesHtmlTest < ActiveSupport::TestCase
  test "returns nil for nil and empty string for blank input" do
    assert_nil Cairn::AgentApi::Shapes.html(nil)
    assert_equal "", Cairn::AgentApi::Shapes.html("")
    assert_equal "", Cairn::AgentApi::Shapes.html("   \n\n  ")
  end

  test "preserves plain text paragraphs, single line breaks, and literal angle brackets" do
    html = Cairn::AgentApi::Shapes.html("First line\nsecond line\n\nSecond <paragraph>.")
    doc = Nokogiri::HTML5.fragment(html)

    paragraphs = doc.css("p")
    assert_equal 2, paragraphs.size
    assert_equal 1, paragraphs[0].css("br").size
    assert_includes paragraphs[0].text, "First line"
    assert_includes paragraphs[0].text, "second line"
    assert_equal "<p>Second &lt;paragraph&gt;.</p>", paragraphs[1].to_html
  end

  test "renders headings and lists" do
    md = <<~MD
      # Plan
      ## Steps

      - First item
      - Second item

      1. Step one
      2. Step two
    MD

    doc = Nokogiri::HTML5.fragment(Cairn::AgentApi::Shapes.html(md))
    assert_equal "Plan", doc.at_css("h1")&.text
    assert_equal "Steps", doc.at_css("h2")&.text
    assert_equal [ "First item", "Second item" ], doc.css("ul > li").map(&:text)
    assert_equal [ "Step one", "Step two" ], doc.css("ol > li").map(&:text)
  end

  test "renders bold, italic, strikethrough, inline code, and fenced code blocks" do
    md = <<~MD
      Use **bold**, *italic*, ~~old~~, and `bin/rails test`.

      ```ruby
      puts "<hello>"
      ```
    MD

    doc = Nokogiri::HTML5.fragment(Cairn::AgentApi::Shapes.html(md))
    assert_equal "bold", doc.at_css("strong")&.text
    assert_equal "italic", doc.at_css("em")&.text
    assert_equal "old", doc.at_css("del")&.text
    assert_equal "bin/rails test", doc.at_css("p code")&.text

    pre = doc.at_css("pre")
    assert pre
    assert_equal "ruby", pre["data-language"]
    code = pre.at_css("code")
    assert_includes code["class"].to_s, "language-ruby"
    assert_equal %(puts "<hello>"\n), code.text
  end

  test "renders GFM tables and links" do
    md = <<~MD
      See [Cairn](https://example.com/cairn).

      | Area | Status |
      | --- | --- |
      | API | Done |
      | Desktop | Ready |
    MD

    doc = Nokogiri::HTML5.fragment(Cairn::AgentApi::Shapes.html(md))
    link = doc.at_css("a")
    assert_equal "https://example.com/cairn", link["href"]
    assert_equal "Cairn", link.text

    assert_equal [ "Area", "Status" ], doc.css("table thead th").map(&:text)
    assert_equal [ "API", "Done", "Desktop", "Ready" ], doc.css("table tbody td").map(&:text)
  end

  test "strips XSS vectors and remote images" do
    md = <<~MD
      Hello

      <script>alert("xss")</script>

      <img src="x" onerror="alert(1)">

      <iframe src="https://evil.example/"></iframe>

      ![tracker](https://evil.example/pixel.png)

      [click me](javascript:alert(1))
    MD

    html = Cairn::AgentApi::Shapes.html(md)
    doc = Nokogiri::HTML5.fragment(html)

    assert_empty doc.css("script, iframe, img")
    assert_empty doc.xpath(".//@*[starts-with(name(), 'on')]")
    assert_no_match(/<script/i, html)
    assert_no_match(/<iframe/i, html)
    assert_no_match(/<img/i, html)
    assert_no_match(/javascript:/i, html)
    assert_includes doc.text, "Hello"
  end

  test "agent API note saves rendered Markdown safely through Action Text" do
    agent = members(:pats_agent)
    project = projects(:alpha)
    project.memberships.find_or_create_by!(member: agent) { |m| m.role = "member" }
    api = Cairn::AgentApi.new(agent)

    result = api.create_note(
      project_id: project.id,
      title: "Release Notes",
      body: "## Summary\n\n- **Fixed** rendering\n- See [docs](https://example.com)\n\n<script>alert(1)</script>"
    )

    note = Note.find(result[:id])
    stored = note.body.body.to_html
    doc = Nokogiri::HTML5.fragment(stored)

    assert_equal "Summary", doc.at_css("h2")&.text
    assert_equal "Fixed", doc.at_css("ul li strong")&.text
    assert_equal "https://example.com", doc.at_css("a")&.[]("href")
    assert_empty doc.css("script")
    assert_no_match(/<script/i, stored)
  end

  # A tag-like cell once sent the table parser round forever: the span_html
  # parser it calls for cells answered without moving on (review B1, 2026-12-21).
  test "renders a table whose cells hold angle brackets, and returns" do
    tables = {
      "tag-like cell" => "| Flag | Meaning |\n|---|---|\n| --out <path> | where to write |",
      "real tag in a cell" => "| a | b |\n|---|---|\n| <img src=x onerror=alert(1)> | 2 |",
      "tag before the first pipe" => "x <img src=x> | a | b |\n|---|---|\n| 1 | 2 |",
      "closing tag and comment" => "| a | b |\n|---|---|\n| </div> | <!-- note --> |",
      "lone bracket" => "| a | b |\n|---|---|\n| 1 < 2 | <|"
    }

    tables.each do |name, markdown|
      html = Timeout.timeout(5, nil, "#{name}: the converter did not return") { Cairn::AgentApi::Shapes.html(markdown) }
      doc = Nokogiri::HTML5.fragment(html)

      assert doc.at_css("table"), "#{name}: no table in #{html}"
      assert_empty doc.css("img, div, script"), "#{name}: raw HTML came through in #{html}"
    end

    cells = Nokogiri::HTML5.fragment(Cairn::AgentApi::Shapes.html(tables["tag-like cell"])).css("td").map(&:text)
    assert_equal [ "--out <path>", "where to write" ], cells
  end
end
