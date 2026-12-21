require "test_helper"

class TransferTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @alpha = projects(:alpha)
    # Pat's second project, with only Pat on it.
    @gamma = Project.start(by: @pat, name: "Gamma")
    @gamma_board = Board.start(project: @gamma, by: @pat, name: "Gamma Board")
    @gamma_list = TodoList.start(project: @gamma, by: @pat, name: "Gamma List")
  end

  test "moving a card to another board in another project drops what does not belong there" do
    card = cards(:frame_walls)
    label = Label.create_for(project: @alpha, by: @pat, name: "Framing")
    card.add_label(label, by: @pat)
    card.revise(by: @pat, assignee_ids: [ @pat.id, @sam.id ])
    card.add_step(by: @pat, title: "Sam's step", assignee_id: @sam.id)
    destination = @gamma_board.columns.second

    moved = Card::Transfer.new(card: card, column: destination, by: @pat).call

    assert_equal card, moved
    assert_equal @gamma_board, moved.board
    assert_equal destination, moved.column
    assert_equal @gamma, moved.project
    assert_equal [ @pat ], moved.assignees.to_a
    assert_empty moved.labels
    assert_nil moved.steps.find_by!(title: "Sam's step").assignee_id
    assert_equal @pat, moved.steps.find_by!(title: "Cut the studs").assignee
    assert moved.events.all? { |event| event.project_id == @gamma.id }
    assert_equal [ [ cards(:hang_doors).id, 0 ] ], Card.active.where(column: columns(:alpha_todo)).ordered.pluck(:id, :position)
  end

  test "moving a card to another board in the same project keeps labels and assignees" do
    other_board = Board.start(project: @alpha, by: @pat, name: "Second")
    card = cards(:frame_walls)
    label = Label.create_for(project: @alpha, by: @pat, name: "Framing")
    card.add_label(label, by: @pat)
    card.revise(by: @pat, assignee_ids: [ @sam.id ])

    moved = Card::Transfer.new(card: card, column: other_board.columns.first, by: @pat).call
    assert_equal other_board, moved.board
    assert_equal [ label ], moved.labels.to_a
    assert_equal [ @sam ], moved.assignees.to_a
  end

  test "duplicating a card copies its title, description and steps unticked" do
    card = cards(:frame_walls)
    card.revise(by: @pat, description: "<p>Studs at 16 inches</p>", assignee_ids: [ @sam.id ])
    card.steps.first.complete!(by: @pat)
    label = Label.create_for(project: @alpha, by: @pat, name: "Framing")
    card.add_label(label, by: @pat)

    copy = Card::Transfer.new(card: card, column: columns(:alpha_doing), by: @pat, mode: "duplicate").call
    assert_not_equal card, copy
    assert_equal card.title, copy.title
    assert_equal card.steps.map(&:title), copy.steps.map(&:title)
    assert copy.steps.none?(&:completed?)
    assert_includes copy.description.to_plain_text, "Studs"
    assert_equal [ label ], copy.labels.to_a
    assert_equal [ @sam ], copy.assignees.to_a
    assert_equal columns(:alpha_todo), card.reload.column

    elsewhere = Card::Transfer.new(card: card, column: @gamma_board.columns.first, by: @pat, mode: "duplicate").call
    assert_empty elsewhere.labels
    assert_empty elsewhere.assignees
  end

  test "a card cannot be moved into a project the member cannot change" do
    card = cards(:frame_walls)
    assert_raises(NotAllowed) { Card::Transfer.new(card: card, column: columns(:beta_todo), by: @pat).call }
    assert_raises(NotAllowed) { Card::Transfer.new(card: card, column: columns(:archived_todo), by: @pat).call }
    assert_equal boards(:alpha_board), card.reload.board
  end

  test "a card the member cannot change cannot be moved out" do
    assert_raises(NotAllowed) { Card::Transfer.new(card: cards(:beta_card), column: columns(:alpha_todo), by: @pat).call }
    assert_raises(NotAllowed) { Card::Transfer.new(card: cards(:frame_walls), column: columns(:beta_todo), by: members(:other)).call }
  end

  test "moving a to-do to a list in another project" do
    todo = todos(:paint)
    todo.revise(by: @pat, assignee_ids: [ @pat.id, @sam.id ])
    moved = Todo::Transfer.new(todo: todo, todo_list: @gamma_list, by: @pat).call

    assert_equal @gamma_list, moved.todo_list
    assert_equal [ @pat ], moved.assignees.to_a
    assert_equal 0, moved.position
    assert_equal [ 0, 1 ], Todo.open.where(todo_list: todo_lists(:punch)).ordered.map(&:position)
    assert moved.events.all? { |event| event.project_id == @gamma.id }
  end

  test "duplicating a to-do to another list" do
    todo = todos(:paint)
    todo.revise(by: @pat, recurrence_rule: "weekly")
    copy = Todo::Transfer.new(todo: todo, todo_list: todo_lists(:later), by: @pat, mode: "duplicate").call
    assert_equal todo_lists(:later), copy.todo_list
    assert_equal "Paint the door", copy.title
    assert_equal todo.due_on, copy.due_on
    assert_equal "weekly", copy.recurrence_rule
    assert_equal todo_lists(:punch), todo.reload.todo_list
  end

  test "a to-do cannot go to a list the member cannot change" do
    assert_raises(NotAllowed) { Todo::Transfer.new(todo: todos(:nails), todo_list: todo_lists(:secret), by: @pat).call }
    assert_raises(NotAllowed) { Todo::Transfer.new(todo: todos(:nails), todo_list: todo_lists(:shelved), by: @pat).call }
    assert_raises(NotAllowed) { Todo::Transfer.new(todo: todos(:hidden), todo_list: todo_lists(:punch), by: @pat).call }
  end

  test "a card moved to another project is hidden from clients, and what pointed at it or from it is cleared" do
    card = cards(:frame_walls)
    card.update!(visible_to_clients: true)
    assert card.revise(by: @pat, description: "<p>See [[Hang the doors]]</p>")
    note = Note.write(project: @alpha, by: @pat, title: "Plan", body: "<p>[[Frame the walls]] [[Hang the doors]]</p>")
    link, = ShareLink.issue!(shareable: card, by: @pat)
    revoked, = ShareLink.issue!(shareable: card, by: @pat)
    revoked.update!(revoked_at: 2.days.ago)
    github = GithubLink.add(card: card, url: "https://github.com/a/b/pull/1", by: @pat)

    moved = Card::Transfer.new(card: card, column: @gamma_board.columns.first, by: @pat).call

    assert_not moved.visible_to_clients?
    assert link.reload.revoked?
    assert_operator revoked.reload.revoked_at, :<, 1.day.ago, "an earlier revoking keeps its time"
    assert_empty moved.outgoing_item_links
    assert_empty moved.incoming_item_links
    assert_equal [ cards(:hang_doors) ], note.outgoing_item_links.map(&:target)
    assert_equal @gamma, github.reload.project
    assert github.valid?
  end

  test "a card moved within its project keeps its share links, clients and references" do
    card = cards(:frame_walls)
    card.update!(visible_to_clients: true)
    note = Note.write(project: @alpha, by: @pat, title: "Plan", body: "<p>[[Frame the walls]]</p>")
    link, = ShareLink.issue!(shareable: card, by: @pat)
    other = Board.start(project: @alpha, by: @pat, name: "Second")

    moved = Card::Transfer.new(card: card, column: other.columns.first, by: @pat).call
    assert moved.visible_to_clients?
    assert_not link.reload.revoked?
    assert_equal [ card ], note.outgoing_item_links.map(&:target)
  end

  test "a to-do moved to another project leaves its references behind" do
    note = Note.write(project: @alpha, by: @pat, title: "Plan", body: "<p>[[Paint the door]]</p>")
    Todo::Transfer.new(todo: todos(:paint), todo_list: @gamma_list, by: @pat).call
    assert_empty note.outgoing_item_links.reload
  end

  test "duplicating a card with a file into another project copies the file" do
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("hello png bytes"),
      filename: "plan.txt",
      content_type: "text/plain",
      metadata: { Upload::UPLOADER_KEY => @pat.id }
    )
    card = cards(:frame_walls)
    attachment_html = ActionText::Attachment.from_attachable(blob).to_html
    assert card.revise(by: @pat, description: "<p>See file</p>#{attachment_html}")

    copy = Card::Transfer.new(card: card, column: @gamma_board.columns.first, by: @pat, mode: "duplicate").call
    assert copy.persisted?
    copied_blobs = copy.formatted_text.body.attachables.grep(ActiveStorage::Blob)
    assert_equal 1, copied_blobs.size
    assert_not_equal blob.id, copied_blobs.first.id
    assert_equal "plan.txt", copied_blobs.first.filename.to_s
    assert_equal "hello png bytes", copied_blobs.first.download
  end

  test "duplicating a to-do with a file into another project copies the file and drops client-only destination assignees" do
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("todo file bytes"),
      filename: "spec.txt",
      content_type: "text/plain",
      metadata: { Upload::UPLOADER_KEY => @pat.id }
    )
    # Sam is a team member on Alpha, but only a client on Gamma.
    Membership.create!(project: @gamma, member: @sam, role: "client")
    todo = todos(:paint)
    attachment_html = ActionText::Attachment.from_attachable(blob).to_html
    assert todo.revise(by: @pat, notes: "<p>Notes</p>#{attachment_html}", assignee_ids: [ @pat.id, @sam.id ])

    copy = Todo::Transfer.new(todo: todo, todo_list: @gamma_list, by: @pat, mode: "duplicate").call
    assert copy.persisted?
    assert_equal [ @pat ], copy.assignees.to_a
    copied_blobs = copy.formatted_text.body.attachables.grep(ActiveStorage::Blob)
    assert_equal 1, copied_blobs.size
    assert_not_equal blob.id, copied_blobs.first.id
    assert_equal "todo file bytes", copied_blobs.first.download
  end
end
