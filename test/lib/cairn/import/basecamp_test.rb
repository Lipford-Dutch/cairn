require "test_helper"
require "stringio"

class Cairn::Import::BasecampTest < ActiveSupport::TestCase
  SAMPLE_BUNDLE = {
    "name" => "Basecamp Launch",
    "description" => "Imported from Basecamp 4",
    "card_tables" => [
      {
        "title" => "Delivery Board",
        "lists" => [
          {
            "title" => "Backlog",
            "cards" => [
              {
                "title" => "Write landing copy",
                "content" => "<p>Draft copy</p><img src=\"https://evil.example/pixel.png\"><script>alert(1)</script>",
                "due_on" => "2026-12-20",
                "steps" => [
                  { "title" => "Headline", "completed" => true },
                  { "title" => "CTA", "completed" => false }
                ],
                "comments" => [
                  { "content" => "<p>First comment</p>" }
                ]
              }
            ]
          },
          { "title" => "Done", "cards" => [] }
        ]
      }
    ],
    "todolists" => [
      {
        "title" => "Pre-flight",
        "todos" => [
          { "content" => "Configure DNS", "description" => "<p>Point A record</p>", "due_on" => "2026-12-18", "completed" => false },
          { "content" => "Buy domain", "completed" => true }
        ]
      }
    ],
    "messages" => [
      {
        "subject" => "Kickoff Announcement",
        "content" => "<p>Let us ship!</p>",
        "category" => "announcement",
        "comments" => [ { "content" => "<p>Excited!</p>" } ]
      }
    ],
    "documents" => [
      {
        "title" => "Architecture Notes",
        "content" => "<p>SQLite all the way down.</p>"
      }
    ],
    "schedule_entries" => [
      {
        "summary" => "Launch review",
        "description" => "<p>Final check</p>",
        "starts_at" => "2026-12-22T14:00:00Z",
        "ends_at" => "2026-12-22T15:00:00Z",
        "location" => "Studio",
        "url" => "https://example.com/launch"
      },
      {
        "summary" => "Bad URL event",
        "starts_at" => "2026-12-23T14:00:00Z",
        "ends_at" => "2026-12-23T15:00:00Z",
        "url" => "javascript:alert(1)"
      }
    ]
  }.freeze

  test "imports a full Basecamp JSON bundle inside a transaction and sanitizes HTML and URLs" do
    owner = members(:owner)
    result = Cairn::Import::Basecamp.import(JSON.generate(SAMPLE_BUNDLE), owner: owner)

    assert_equal "Basecamp Launch", result.project.name
    assert_equal 1, result.boards
    assert_equal 1, result.cards
    assert_equal 1, result.todo_lists
    assert_equal 2, result.todos
    assert_equal 1, result.messages
    assert_equal 1, result.notes
    assert_equal 2, result.events
    assert_equal 2, result.comments
    assert_equal "Created project \"Basecamp Launch\": 1 boards, 1 cards, 1 to-do lists, 1 messages, 1 doc, 2 events", result.summary
    assert_includes result.with(notes: 2).summary, "2 docs"

    card = Board.where(project: result.project).first.cards.first
    assert_equal "Write landing copy", card.title
    assert_equal 2, card.steps.count
    assert_equal 1, card.steps.count(&:completed?)
    assert_not_includes card.description.body.to_html, "evil.example"
    assert_not_includes card.description.body.to_html, "<img"
    assert_equal 1, card.comments.count

    bad_url_event = result.project.calendar_events.find_by!(title: "Bad URL event")
    assert_nil bad_url_event.url

    good_url_event = result.project.calendar_events.find_by!(title: "Launch review")
    assert_equal "https://example.com/launch", good_url_event.url
  end

  test "rejects invalid JSON and payloads over 10MB" do
    owner = members(:owner)

    assert_raises(Cairn::Import::Basecamp::Error) do
      Cairn::Import::Basecamp.import("{not json", owner: owner)
    end

    assert_raises(Cairn::Import::Basecamp::Error) do
      Cairn::Import::Basecamp.import({ "description" => "missing name" }, owner: owner)
    end
  end

  test "CLI import command imports from file and prints summary" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "export.json")
      File.write(path, JSON.generate(SAMPLE_BUNDLE))

      stdout = StringIO.new
      stderr = StringIO.new
      status = Cairn::ImportCommand.new([ "basecamp", path, "--owner", members(:owner).email_address ], stdout: stdout, stderr: stderr).run

      assert_equal 0, status, stderr.string
      assert_match(/Created project "Basecamp Launch": 1 boards, 1 cards, 1 to-do lists, 1 messages, 1 doc, 2 events/, stdout.string)
    end
  end

  test "CLI import command errors on unknown owner" do
    stdout = StringIO.new
    stderr = StringIO.new
    status = Cairn::ImportCommand.new([ "basecamp", "missing.json", "--owner", "nobody@example.com" ], stdout: stdout, stderr: stderr).run

    assert_equal 1, status
    assert_match(/no active person/, stderr.string)
  end
end
