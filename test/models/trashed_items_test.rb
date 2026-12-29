require "test_helper"
require Rails.root.join("db/migrate/20261209090001_clear_positions_of_trashed_cards_and_todos")
require Rails.root.join("db/migrate/20261221180730_clear_position_on_trashed_todos")

# A trashed item is out of reach until it is restored: it does not move, take
# a place in a column, or show in the calendar, feeds or "Referenced by".
class TrashedItemsTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @alpha = projects(:alpha)
    @card = cards(:frame_walls)
    @stale = Card.find(@card.id)
  end

  test "a trashed card is not moved, so its column never locks" do
    @card.trash!(by: @pat)
    [ @card, @stale ].each do |card|
      assert_raises(NotAllowed) { card.move_to(columns(:alpha_doing), position: 0, by: @pat) }
    end
    assert_equal [ columns(:alpha_todo), nil ], [ @card.reload.column, @card.position ]
    assert_column_moves
  end

  test "a trashed card is neither transferred nor duplicated" do
    @card.trash!(by: @pat)
    other = Board.start(project: @alpha, by: @pat, name: "Second")
    [ @card, @stale ].each do |card|
      %w[ move duplicate ].each do |mode|
        assert_raises(ArgumentError) { Card::Transfer.new(card: card, column: other.columns.first, by: @pat, mode: mode).call }
      end
    end
    assert_nil @card.reload.position
    assert_equal 0, other.cards.count
  end

  test "a trashed card is neither archived nor restored from the archive" do
    @card.trash!(by: @pat)
    [ @card, @stale ].each { |card| assert_raises(NotAllowed) { card.archive!(by: @pat) } }
    [ @card, @stale ].each { |card| assert_raises(NotAllowed) { card.restore!(by: @pat) } }
    assert_not @card.reload.archived?
    assert_nil @card.position

    assert @card.restore_from_trash!(by: @pat)
    @card.archive!(by: @pat)
    @card.restore!(by: @pat)
    assert_not_nil @card.reload.position
  end

  test "a trashed item is not edited, reacted to, subscribed to or commented on, nor are its steps and comments" do
    step, todo = steps(:studs), todos(:nails)
    comment = @card.comment(by: @pat, body: "<p>Hello</p>")
    [ @card, todo ].each { |item| item.trash!(by: @pat) }
    access = Access.new(@pat)

    [ @card, step, comment, todo ].each do |record|
      assert_not access.change?(record.reload), record.class.name
      assert access.change_trashed?(record), record.class.name
    end
    [ -> { @card.revise(by: @pat, title: "New") }, -> { todo.revise(by: @pat, title: "New") },
      -> { @card.add_step(by: @pat, title: "New") }, -> { step.complete!(by: @pat) }, -> { step.remove(by: @pat) },
      -> { comment.revise(by: @pat, body: "<p>New</p>") }, -> { comment.remove(by: @pat) },
      -> { @card.comment(by: @pat, body: "<p>New</p>") }, -> { todo.comment(by: @pat, body: "<p>New</p>") },
      -> { Reaction.toggle(reactable: @card, by: @pat, emoji: "👍") }, -> { Reaction.toggle(reactable: comment, by: @pat, emoji: "👍") },
      -> { Subscription.toggle(subscribable: todo, by: @pat) } ].each { |write| assert_raises(NotAllowed, &write) }
    assert_not access.comment_on?(@card)
    assert_not todo.commenting_allowed?(access)

    @card.restore_from_trash!(by: @pat)
    assert access.change?(step.reload)
    assert access.change?(comment.reload)
  end

  test "a copy loaded before the item was trashed changes nothing, however it is written" do
    todo, step, note = todos(:nails), steps(:studs), notes(:spec)
    file, link = upload_to_project(@alpha, "photo.png", by: @pat), ProjectLink.add(project: @alpha, by: @pat, url: "https://example.com", title: "Plans")
    comment = @card.comment(by: @pat, body: "<p>Before</p>")
    vote = @card.start_vote(by: @pat)
    label = Label.create_for(project: @alpha, by: @pat, name: "Urgent", color: "coral")
    items = [ @card, todo, messages(:kickoff), note, file, link ]
    # Each write gets two copies of its own, both loaded before the trashing.
    fresh = ->(record) { Array.new(2) { record.class.find(record.id).tap { |copy| copy.try(:card); copy.try(:commentable); copy.try(:votable) } } }
    writes = {
      "card" => [ fresh.(@card), ->(card) { card.revise(by: @pat, title: "New") } ],
      "card move" => [ fresh.(@card), ->(card) { card.move_to(columns(:alpha_doing), position: 0, by: @pat) } ],
      "new step" => [ fresh.(@card), ->(card) { card.add_step(by: @pat, title: "New") } ],
      "card label" => [ fresh.(@card), ->(card) { card.add_label(label, by: @pat) } ],
      "card blocker" => [ fresh.(@card), ->(card) { card.add_blocker(cards(:hang_doors), by: @pat) } ],
      "pull request" => [ fresh.(@card), ->(card) { GithubLink.add(card: card, url: "https://github.com/a/b/pull/1", by: @pat) } ],
      "share link" => [ fresh.(@card), ->(card) { ShareLink.issue!(shareable: card, by: @pat) } ],
      "card reaction" => [ fresh.(@card), ->(card) { Reaction.toggle(reactable: card, by: @pat, emoji: "👍") } ],
      "card comment" => [ fresh.(@card), ->(card) { card.comment(by: @pat, body: "<p>Findable afterwards</p>") } ],
      "to-do" => [ fresh.(todo), ->(copy) { copy.revise(by: @pat, title: "New") } ],
      "to-do assignees" => [ fresh.(todo), ->(copy) { copy.revise(by: @pat, assignee_ids: [ members(:teammate).id ]) } ],
      "to-do comment" => [ fresh.(todo), ->(copy) { copy.comment(by: @pat, body: "<p>Findable afterwards</p>") } ],
      "to-do subscription" => [ fresh.(todo), ->(copy) { Subscription.toggle(subscribable: copy, by: @pat) } ],
      "step" => [ fresh.(step), ->(copy) { copy.revise(by: @pat, title: "New") } ],
      "step done" => [ fresh.(step), ->(copy) { copy.complete!(by: @pat) } ],
      "step move" => [ fresh.(step), ->(copy) { copy.move_to(0, by: @pat) } ],
      "step removal" => [ fresh.(step), ->(copy) { copy.remove(by: @pat) } ],
      "comment" => [ fresh.(comment), ->(copy) { copy.revise(by: @pat, body: "<p>Findable afterwards</p>") } ],
      "comment removal" => [ fresh.(comment), ->(copy) { copy.remove(by: @pat) } ],
      "ballot" => [ fresh.(vote), ->(copy) { copy.cast_ballot(by: @pat, choice: "approve") } ],
      "message" => [ fresh.(messages(:kickoff)), ->(copy) { copy.revise(by: @pat, title: "New") } ],
      "message comment" => [ fresh.(messages(:kickoff)), ->(copy) { copy.comment(by: @pat, body: "<p>Findable afterwards</p>") } ],
      "note" => [ fresh.(note), ->(copy) { copy.revise(by: @pat, body: "<p>New</p>") } ],
      "file" => [ fresh.(file), ->(copy) { copy.revise(by: @pat, title: "New") } ],
      "file removal" => [ fresh.(file), ->(copy) { copy.remove(by: @pat) } ],
      "link" => [ fresh.(link), ->(copy) { copy.revise(by: @pat, title: "New") } ]
    }
    items.each { |item| item.trash!(by: @pat) }
    counted = [ Card, Step, Todo, Comment, Reaction, Vote, Ballot, CardLabel, CardDependency, GithubLink, ShareLink, Subscription, ProjectFile, NoteRevision, Event ]
    state = -> { [ *items, step, comment ].map { |record| record.class.find(record.id).attributes } + counted.map(&:count) }
    before = state.call

    writes.each do |name, (copies, write)|
      copies.each { |copy| assert_raises(NotAllowed, name) { write.call(copy) } }
    end
    assert_equal before, state.call
    assert_empty todo.reload.assignees.where(id: members(:teammate).id)
    assert_empty SearchEntry.where("search_entries MATCH ?", "Findable").to_a
  end

  test "the write itself asks the database, for an item trashed after access was checked" do
    copy, step = Card.find(@card.id), steps(:studs)
    step.card
    @card.trash!(by: @pat)
    assert_raises(NotAllowed) { copy.update!(title: "New") }
    assert_raises(NotAllowed) { step.update!(title: "New") }
    assert_raises(NotAllowed) { step.destroy! }
    assert_raises(NotAllowed) { copy.comments.create!(author: @pat, body: "<p>New</p>") }

    assert Card.find(@card.id).purge!(by: @pat), "deleting it for good still takes its steps along"
    assert_not Step.exists?(step.id)
  end

  test "a work request read before its item went gives no description, in the trash or deleted for good" do
    todo = todos(:nails)
    [ [ @card, :description ], [ todo, :notes ] ].each do |item, field|
      assert item.revise(by: @pat, field => "<p>Door code 4711</p>")
      request = assign_agent(item)
      read = -> { request.text("https://cairn.example.com") }
      assert request.item
      assert_match "4711", read.call

      item.trash!(by: @pat)
      assert_no_match "4711", read.call
      item.purge!(by: @pat)
      assert request.association(:item).loaded?
      assert_no_match "4711", read.call
      assert_match request.title, read.call
    end
  end

  test "a merged pull request leaves a trashed card in the trash" do
    link = GithubLink.add(card: @card, url: "https://github.com/a/b/pull/1", by: @pat)
    @card.trash!(by: @pat)
    link.update!(state: "merged")
    assert_not link.complete_card!
    assert_nil @card.reload.position
    assert_column_moves
  end

  test "the calendar and its feed leave out trashed cards, their steps and trashed to-dos" do
    day = Date.current + 2
    assert @card.revise(by: @pat, due_on: day)
    step = @card.add_step(by: @pat, title: "Trashed with its card", due_on: day)
    todo = todos(:nails)
    assert todo.revise(by: @pat, due_on: day)
    feed, = CalendarFeed.issue!(member: @pat)
    records = -> { Calendar::Grid.new(@pat, start_date: day).items_on(day).map(&:record) }
    titles = [ "[Card] Frame the walls", "[Step] Trashed with its card", "[To-do] Buy nails" ]
    assert_empty [ @card, step, todo ] - records.call
    titles.each { |title| assert_includes feed.to_ics, title }

    @card.trash!(by: @pat)
    todo.trash!(by: @pat)
    assert_empty [ @card, step, todo ] & records.call
    titles.each { |title| assert_not_includes feed.to_ics, title }
  end

  test "the migration clears the places trashed cards and to-dos were given" do
    @card.trash!(by: @pat)
    todos(:nails).trash!(by: @pat)
    @card.update_columns(position: 40)
    todos(:nails).update_columns(position: 40)
    kept = [ cards(:hang_doors).reload.position, todos(:paint).reload.position ]

    ActiveRecord::Migration.suppress_messages { ClearPositionsOfTrashedCardsAndTodos.new.up }
    assert_equal [ nil, nil ], [ @card.reload.position, todos(:nails).reload.position ]
    assert_equal kept, [ cards(:hang_doors).reload.position, todos(:paint).reload.position ]
  end

  test "a trashed to-do cannot be moved, completed, reopened or transferred" do
    todo = todos(:nails)
    stale = Todo.find(todo.id)
    todo.trash!(by: @pat)

    [ todo, stale ].each do |record|
      assert_raises(ArgumentError) { record.move(by: @pat, to: todo_lists(:later)) }
      assert_raises(ArgumentError) { record.complete!(by: @pat) }
      assert_raises(ArgumentError) { record.reopen!(by: @pat) }
      assert_raises(ArgumentError) { Todo::Transfer.new(todo: record, todo_list: todo_lists(:later), by: @pat, mode: "move").call }
      assert_raises(ArgumentError) { Todo::Transfer.new(todo: record, todo_list: todo_lists(:later), by: @pat, mode: "duplicate").call }
    end

    assert_nil todo.reload.position
    assert_equal todo_lists(:punch), todo.todo_list
    # The list still saves orders without colliding on a trashed to-do's position.
    todos(:trim).move(by: @pat, to: todo_lists(:punch), position: 0)
    assert_equal 0, todos(:trim).reload.position
  end

  test "ClearPositionOnTrashedTodos clears positions of trashed to-dos only" do
    todos(:nails).trash!(by: @pat)
    todos(:nails).update_columns(position: 99)
    kept = todos(:paint).reload.position

    ActiveRecord::Migration.suppress_messages { ClearPositionOnTrashedTodos.new.up }
    assert_nil todos(:nails).reload.position
    assert_equal kept, todos(:paint).reload.position
  end

  private
    # What a place held by a trashed card breaks: any later move in its column.
    def assert_column_moves
      [ columns(:alpha_doing), columns(:alpha_done), columns(:alpha_todo) ].each do |column|
        cards(:hang_doors).move_to(column, position: 0, by: @pat)
        assert_equal column, cards(:hang_doors).reload.column
      end
    end
end
