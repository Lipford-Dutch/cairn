require "test_helper"

class MarkdownExportTest < ActiveSupport::TestCase
  test "formatted text becomes readable Markdown" do
    html = <<~HTML
      <h2>Plan</h2>
      <p>Some <strong>bold</strong>, <em>italic</em> and <code>code</code> with <a href="https://example.com">a link</a>.</p>
      <ul><li>One</li><li>Two<ul><li>Nested</li></ul></li></ul>
      <ol><li>First</li><li>Second</li></ol>
      <pre data-language="ruby"><code>puts "hi"
      x = 1</code></pre>
      <blockquote><p>Quoted</p></blockquote>
    HTML
    markdown = MarkdownExport.from_html(html)
    assert_includes markdown, "## Plan"
    assert_includes markdown, "Some **bold**, _italic_ and `code` with [a link](https://example.com)."
    assert_includes markdown, "- One\n- Two\n  - Nested"
    assert_includes markdown, "1. First\n2. Second"
    assert_includes markdown, "```ruby\nputs \"hi\"\nx = 1\n```"
    assert_includes markdown, "> Quoted"
  end

  test "a card exports its title, facts, description and steps as a checklist" do
    card = cards(:frame_walls)
    card.revise(by: members(:person), description: "<p>Use <strong>16in</strong> centers.</p>")
    export = MarkdownExport.new(card.reload)
    markdown = export.to_markdown
    assert_equal "frame-the-walls.md", export.filename
    assert markdown.start_with?("# Frame the walls\n")
    assert_includes markdown, "- Board: Build Board"
    assert_includes markdown, "Use **16in** centers."
    assert_includes markdown, "## Steps"
    assert_match(/^- \[x\] /, markdown)
    assert_match(/^- \[ \] /, markdown)
  end

  test "a card export marks finished dependencies in both directions" do
    pat = members(:person)
    walls, footing, doors = cards(:frame_walls, :pour_footing, :hang_doors)
    walls.add_blocker(footing, by: pat)
    doors.add_blocker(walls, by: pat)
    footing.move_to(columns(:alpha_done), position: 0, by: pat)
    doors.move_to(columns(:alpha_done), position: 1, by: pat)

    markdown = MarkdownExport.new(walls, seen_by: Access.new(pat)).to_markdown
    assert_includes markdown, "- Blocked by: Pour the footing (Finished)"
    assert_includes markdown, "- Blocking: Hang the doors (Finished)"
  end

  test "a note exports with its author" do
    markdown = MarkdownExport.new(notes(:spec)).to_markdown
    assert_includes markdown, "# Spec"
    assert_includes markdown, "- Author: Pat Person"
  end
end
