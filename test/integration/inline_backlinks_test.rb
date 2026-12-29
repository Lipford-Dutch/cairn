require "test_helper"

class InlineBacklinksTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    @pat = members(:person)
    @teammate = members(:teammate)
    @card = cards(:frame_walls)
  end

  test "card description renders clickable backlink chips in full page and quick-peek drawer" do
    note = Note.write(project: @alpha, by: @pat, title: "Cairn UI/UX Redesign Report (v0.2.0+)", body: "<p>Report body.</p>")
    @card.update!(description: "<p>See [[Cairn UI/UX Redesign Report (v0.2.0+)]] for details.</p>")

    sign_in_as @teammate
    get project_card_path(@alpha, @card)
    assert_response :success
    assert_select ".card-description a.backlink-chip[href=?][data-turbo-frame='_top']", project_note_path(@alpha, note), text: note.title
    assert_select ".card-description a.backlink-chip[title=?]", "Doc: #{note.title}"

    get project_card_path(@alpha, @card), headers: { "Turbo-Frame" => "card_drawer" }
    assert_response :success
    assert_select "turbo-frame#card_drawer .card-description a.backlink-chip[href=?]", project_note_path(@alpha, note), text: note.title
  end

  test "notes, messages, and todos render clickable backlinks" do
    note = Note.write(project: @alpha, by: @pat, title: "Framing checklist", body: "<p>Tracks [[Frame the walls]].</p>")
    message = Message.write(project: @alpha, by: @pat, title: "Weekly update", body: "<p>Read [[Framing checklist]].</p>")
    todo = todos(:nails)
    todo.update!(notes: "<p>Linked to [[Weekly update]] and [[Frame the walls]].</p>")

    sign_in_as @teammate

    get project_note_path(@alpha, note)
    assert_response :success
    assert_select ".writing__body a.backlink-chip[href=?]", project_card_path(@alpha, @card), text: @card.title

    get project_message_path(@alpha, message)
    assert_response :success
    assert_select ".writing__body a.backlink-chip[href=?]", project_note_path(@alpha, note), text: note.title

    get project_todo_path(@alpha, todo)
    assert_response :success
    assert_select ".todo-notes a.backlink-chip[href=?]", project_message_path(@alpha, message), text: message.title
    assert_select ".todo-notes a.backlink-chip[href=?]", project_card_path(@alpha, @card), text: @card.title
  end

  test "never converts backlink syntax inside code, pre, or existing links" do
    note = Note.write(project: @alpha, by: @pat, title: "Target Doc", body: "<p>Hello.</p>")
    @card.update!(description: %(<p>Live [[Target Doc]] and <code>[[Target Doc]]</code></p><pre>[[Target Doc]]</pre><p><a href="https://example.com">[[Target Doc]]</a></p>))

    sign_in_as @teammate
    get project_card_path(@alpha, @card)
    assert_response :success

    assert_select ".card-description a.backlink-chip", count: 1, text: note.title
    assert_select ".card-description code", text: "[[Target Doc]]"
    assert_select ".card-description code a.backlink-chip", count: 0
    assert_select ".card-description pre", text: "[[Target Doc]]"
    assert_select ".card-description pre a.backlink-chip", count: 0
    assert_select ".card-description a[href='https://example.com']", text: "[[Target Doc]]"
  end

  test "draft isolation: hidden draft references never leak as links to other members" do
    draft = Note.write(project: @alpha, by: @pat, title: "Secret Draft Plan", body: "<p>Private.</p>", draft: true)
    @card.update!(description: "<p>Waiting on [[Secret Draft Plan]] before launch.</p>")

    # Another member on the same project must NOT see a link or href to the draft.
    sign_in_as @teammate
    get project_card_path(@alpha, @card)
    assert_response :success
    assert_select ".card-description a.backlink-chip", count: 0
    assert_includes response.body, "[[Secret Draft Plan]]"
    assert_not_includes response.body, project_note_path(@alpha, draft)

    # Even the workspace owner cannot see another member's draft.
    sign_in_as members(:owner)
    get project_card_path(@alpha, @card)
    assert_response :success
    assert_select ".card-description a.backlink-chip", count: 0
    assert_not_includes response.body, project_note_path(@alpha, draft)

    # The draft's own author CAN see and click the inline backlink.
    sign_in_as @pat
    get project_card_path(@alpha, @card)
    assert_response :success
    assert_select ".card-description a.backlink-chip[href=?]", project_note_path(@alpha, draft), text: draft.title
  end

  test "unresolved and cross-project references stay plain escaped text" do
    @card.update!(description: "<p>Unknown [[Does Not Exist]] and other [[#{cards(:beta_card).title}]].</p>")

    sign_in_as @pat
    get project_card_path(@alpha, @card)
    assert_response :success
    assert_select ".card-description a.backlink-chip", count: 0
    assert_includes response.body, "[[Does Not Exist]]"
    assert_includes response.body, "[[#{cards(:beta_card).title}]]"
  end

  test "a trashed item is neither linked to nor listed as referring" do
    note = Note.write(project: @alpha, by: @pat, title: "Framing notes", body: "<p>About [[Frame the walls]].</p>")
    @card.update!(description: "<p>See [[Framing notes]].</p>")
    sign_in_as @pat
    get project_card_path(@alpha, @card)
    assert_select "a[href=?]", project_note_path(@alpha, note)

    note.trash!(by: @pat)
    get project_card_path(@alpha, @card)
    assert_response :success
    assert_select "a[href=?]", project_note_path(@alpha, note), count: 0

    # With no ItemLink, the title alone does not find it either.
    ItemLink.delete_all
    get project_card_path(@alpha, @card)
    assert_select "a[href=?]", project_note_path(@alpha, note), count: 0
  end

  test "comments render [[Title]] backlinks and bare http(s) URLs are autolinked safely" do
    note = Note.write(project: @alpha, by: @pat, title: "Release checklist", body: "<p>Steps.</p>")
    @card.comment(by: @pat, body: "<p>See [[Release checklist]] and https://example.com/docs/v1. Also (http://example.org/foo_(bar)).</p>")
    @card.comment(by: @pat, body: %(<p>Skip <code>https://code.example.com</code>, <a href="https://linked.example.com">https://linked.example.com</a>, ftp://files.example.com and javascript:alert(1).</p><pre>https://pre.example.com</pre>))

    sign_in_as @teammate
    get project_card_path(@alpha, @card)
    assert_response :success

    assert_select ".comment__body a.backlink-chip[href=?]", project_note_path(@alpha, note), text: note.title
    assert_select ".comment__body a[href='https://example.com/docs/v1'][rel='noopener noreferrer']", text: "https://example.com/docs/v1"
    assert_select ".comment__body a[href='http://example.org/foo_(bar)']", text: "http://example.org/foo_(bar)"
    assert_select ".comment__body code a", count: 0
    assert_select ".comment__body pre a", count: 0
    assert_select ".comment__body a[href='https://linked.example.com']", count: 1
    assert_select ".comment__body a[href^='ftp:']", count: 0
    assert_select ".comment__body a[href^='javascript:']", count: 0
  end

  test "bare http(s) URLs in descriptions written via plain text are autolinked" do
    @card.update!(description: Cairn::AgentApi::Shapes.html("Check https://example.com/api-ref, thanks!"))

    sign_in_as @teammate
    get project_card_path(@alpha, @card)
    assert_response :success
    assert_select ".card-description a[href='https://example.com/api-ref']", text: "https://example.com/api-ref"
  end
end
