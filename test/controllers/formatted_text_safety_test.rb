require "test_helper"

# Formatted text is rendered safely: a body with script tags, an event
# handler and a javascript: link comes back with all three neutralised.
class FormattedTextSafetyTest < ActionDispatch::IntegrationTest
  HOSTILE = <<~HTML
    <p>Hello</p>
    <script>alert("body-script")</script>
    <p onclick="alert('body-onclick')">Click</p>
    <a href="javascript:alert('body-link')">a link</a>
    <a href="JaVaScRiPt&#58;alert('body-link2')">another</a>
    <img src="x" onerror="alert('body-img')">
    <iframe src="https://example.com/"></iframe>
    <a href="https://example.com/ok">fine link</a>
  HTML

  setup do
    sign_in_as members(:person)
    @alpha = projects(:alpha)
  end

  def assert_neutralised(html)
    body = Nokogiri::HTML(html).at_css(".writing__body")
    assert body, "no body rendered"
    assert_empty body.css("script, iframe")
    assert_empty body.xpath(".//@*[starts-with(name(), 'on')]")
    body.css("[href], [src]").each do |node|
      assert_no_match(/\A\s*javascript:/i, node["href"] || node["src"])
    end
    assert_no_match(/<script>alert/, html)
    assert_includes body.text, "Hello"
    assert_select body, "a[href='https://example.com/ok']", "fine link"
  end

  test "a message body" do
    post project_messages_path(@alpha), params: { message: { title: "<script>alert('title')</script>", body: HOSTILE } }
    follow_redirect!
    assert_neutralised response.body
    assert_select "h1", "<script>alert('title')</script>"
  end

  test "a note body" do
    post project_notes_path(@alpha), params: { note: { title: "Hostile", body: HOSTILE } }
    follow_redirect!
    assert_neutralised response.body
  end
end
