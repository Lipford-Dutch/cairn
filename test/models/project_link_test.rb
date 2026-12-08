require "test_helper"

class ProjectLinkTest < ActiveSupport::TestCase
  setup do
    @project = projects(:alpha)
    @pat = members(:person)
  end

  def add(url, **options)
    ProjectLink.add(project: @project, by: @pat, url: url, **options)
  end

  test "an http or https address is taken, titled by its host when no title is given" do
    link = add("https://www.example.com/plans?id=4")
    assert link.persisted?
    assert_equal "example.com", link.title
    assert add("http://intranet.local/wiki", title: "Wiki").persisted?
    assert add("  HTTPS://Example.com/  ").persisted?
  end

  test "anything but an http or https address is refused" do
    [ "javascript:alert(1)", "JavaScript:alert(document.cookie)", " javascript:alert(1)",
      "data:text/html,<script>alert(1)</script>", "vbscript:msgbox(1)", "file:///etc/passwd",
      "ftp://example.com/file", "//example.com", "example.com", "https://", "http:/example.com",
      "https://exa mple.com", "https://example.com/\u0000x", "java\nscript:alert(1)", "" ].each do |url|
      link = add(url, title: "Bad")
      assert_not link.persisted?, url.inspect
      assert link.errors[:url].any?, url.inspect
    end
  end

  test "editing cannot turn a link into a script" do
    link = add("https://example.com")
    assert_not link.revise(by: @pat, url: "javascript:alert(1)")
    assert_equal "https://example.com", link.reload.url
  end

  test "only those who may change the project add, edit or delete links" do
    assert_raises(NotAllowed) { ProjectLink.add(project: @project, by: members(:other), url: "https://example.com") }
    link = add("https://example.com")
    assert_raises(NotAllowed) { link.revise(by: members(:other), title: "Taken") }
    assert_raises(NotAllowed) { link.remove(by: members(:other)) }
  end

  test "search finds it by title, address and description" do
    link = add("https://specs.example.com/footings", title: "Footing spec", description: "Engineer's stamped copy")
    %w[ footing specs stamped ].each do |word|
      assert_equal [ link ], Search.new(members(:teammate), word, kind: "link").results.map(&:record), word
    end
  end
end
