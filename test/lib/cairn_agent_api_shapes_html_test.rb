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

  test "a code block's language comes back from the Markdown export as it was sent" do
    %w[ c# c++ objective-c++ f# C# node.js diff-ruby ruby ].each do |label|
      html = Cairn::AgentApi::Shapes.html("```#{label}\nx = 1\n```")
      assert_equal label, Nokogiri::HTML5.fragment(html).at_css("pre")["data-language"]
      assert_equal "```#{label}\nx = 1\n```", MarkdownExport.from_html(html)
    end
  end

  test "a code block's label keeps the part before what no label holds" do
    { "ruby:app/models/card.rb" => "ruby", "js{1,3}" => "js", "text/html" => "text" }.each do |sent, label|
      html = Cairn::AgentApi::Shapes.html("```#{sent}\nx = 1\n```")
      assert_equal label, Nokogiri::HTML5.fragment(html).at_css("pre")["data-language"], sent
      assert_equal "```#{label}\nx = 1\n```", MarkdownExport.from_html(html), sent
    end
  end

  test "a code block saved with part of its language is exported with all of it" do
    assert_equal "```c#\nx = 1\n```", MarkdownExport.from_html(%(<pre data-language="c"><code class="language-c#">x = 1\n</code></pre>))
    assert_equal "```ruby\nx = 1\n```", MarkdownExport.from_html(%(<pre data-language="ruby">x = 1</pre>)), "as the editor saves it"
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
  # parser it calls for cells answered without moving on.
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

  test "text that takes too long to read is refused as invalid, never left running" do
    limit = Cairn::AgentApi::Shapes.markdown_time_limit
    Cairn::AgentApi::Shapes.markdown_time_limit = 0.001
    long = "| a | <b> |\n|---|---|\n| [x](y) | - <z> |\n\n" * 2_000
    error = assert_raises(Cairn::AgentApi::Invalid) { Cairn::AgentApi::Shapes.html(long) }
    assert_match(/took too long/, error.message)
  ensure
    Cairn::AgentApi::Shapes.markdown_time_limit = limit
  end

  test "a reader that fails because it was cut off is refused the same way, and any other failure is not hidden" do
    limit = Cairn::AgentApi::Shapes.markdown_time_limit
    parse = Cairn::AgentApi::Shapes::MarkdownParser.method(:parse)
    Cairn::AgentApi::Shapes::MarkdownParser.define_singleton_method(:parse) { |*| begin; sleep 0.05; ensure; "" + nil; end }
    Cairn::AgentApi::Shapes.markdown_time_limit = 0.01
    error = assert_raises(Cairn::AgentApi::Invalid) { Cairn::AgentApi::Shapes.html("text") }
    assert_match(/took too long/, error.message)

    Cairn::AgentApi::Shapes.markdown_time_limit = 5
    assert_raises(TypeError) { Cairn::AgentApi::Shapes.html("text") }
  ensure
    Cairn::AgentApi::Shapes::MarkdownParser.define_singleton_method(:parse, parse)
    Cairn::AgentApi::Shapes.markdown_time_limit = limit
  end

  test "Markdown nested too deep to read is refused as invalid" do
    error = assert_raises(Cairn::AgentApi::Invalid) { Cairn::AgentApi::Shapes.html("> " * 5_000 + "deep") }
    assert_match(/nested too deep/, error.message)
  end

  test "an agent's comment that takes too long is a plain 422" do
    limit = Cairn::AgentApi::Shapes.markdown_time_limit
    Cairn::AgentApi::Shapes.markdown_time_limit = 0.001
    api = Cairn::AgentApi.new(members(:person))
    error = assert_raises(Cairn::AgentApi::Invalid) do
      api.add_comment("card", cards(:frame_walls).id, body: "| a | <b> |\n|---|---|\n| 1 | 2 |\n\n" * 2_000)
    end
    assert_match(/took too long/, error.message)
    assert_empty cards(:frame_walls).comments
  ensure
    Cairn::AgentApi::Shapes.markdown_time_limit = limit
  end

  # Tag-like text wherever Markdown nests it: cells, list items, link text and
  # targets, headings, quotes. Every mix must come back promptly as text,
  # with no raw HTML let through.
  test "fuzz: tag-like text in tables, lists and links always returns, and stays text" do
    random = Random.new(20261221)
    tags = [ "<path>", "<b>", "</td>", "<img src=x onerror=alert(1)>", "<!-- x -->", "<", ">", "<<a>>", "<a href='javascript:x'>",
      "<script>alert(1)</script>", "<x y=\"|\">", "`<code>`", "<id>", "<", "<br/>", "&lt;", "<https://example.com>", "<div", "<|>" ]
    words = [ "word", "--out", "|", "*", "**", "[", "]", "(", ")", "`", "\\", "1.", "-", "~~", "_", "!" ]
    fragment = -> { Array.new(random.rand(1..5)) { random.rand < 0.5 ? tags.sample(random: random) : words.sample(random: random) }.join(" ") }
    shapes = [
      -> { "| #{fragment.call} | #{fragment.call} |\n|---|---|\n| #{fragment.call} | #{fragment.call} |" },
      -> { "#{fragment.call} | a |\n|---|---|\n| #{fragment.call} |" },
      -> { "- #{fragment.call}\n  - #{fragment.call}\n1. #{fragment.call}" },
      -> { "[#{fragment.call}](#{fragment.call}) and [x](https://example.com/#{fragment.call})" },
      -> { "# #{fragment.call}\n\n> #{fragment.call}\n\n#{fragment.call}" },
      -> { "- | #{fragment.call} |\n  |---|\n  | [#{fragment.call}](<#{fragment.call}>) |" }
    ]

    300.times do |round|
      markdown = Array.new(random.rand(1..3)) { shapes.sample(random: random).call }.join("\n\n")
      html = Timeout.timeout(5, nil, "round #{round} did not return: #{markdown.inspect}") { Cairn::AgentApi::Shapes.html(markdown) }
      doc = Nokogiri::HTML5.fragment(html)
      assert_empty doc.css("script, img, div, br + script, iframe, [onerror]"), "round #{round}: raw HTML from #{markdown.inspect}: #{html}"
      assert_empty doc.css("a[href^='javascript']"), "round #{round}: a script link from #{markdown.inspect}"
    end
  end
end
