require "test_helper"

class CardDependencyTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @walls = cards(:frame_walls)
    @doors = cards(:hang_doors)
    @footing = cards(:pour_footing)
  end

  test "a card is blocked by another and the other is blocking it" do
    link = @doors.add_blocker(@walls, by: @pat)

    assert link.persisted?
    assert_equal [ @walls ], @doors.blockers.to_a
    assert_equal [ @doors ], @walls.blocked_cards.to_a
    assert_equal [ [ @walls, false ] ], @doors.blockers_with_state
    assert_equal [ [ @doors, false ] ], @walls.blocking_with_state
    assert @doors.blocked?
    assert_not @walls.blocked?

    assert @doors.remove_blocker(@walls, by: @pat)
    assert_empty @doors.reload.blockers
    assert_not @doors.blocked?
  end

  test "adding the same blocker twice keeps one link" do
    @doors.add_blocker(@walls, by: @pat)
    assert @doors.add_blocker(@walls, by: @pat).persisted?
    assert_equal 1, CardDependency.where(card: @doors).count
  end

  test "a card cannot block itself" do
    link = @doors.add_blocker(@doors, by: @pat)
    assert_not link.persisted?
    assert_includes link.errors.full_messages, "A card cannot block itself"
  end

  test "only a card in the same project can block it" do
    link = @doors.add_blocker(cards(:beta_card), by: @pat)
    assert_not link.persisted?
    assert_includes link.errors.full_messages, "Only a card in the same project can block it"
  end

  test "no loops, direct or through other cards" do
    @doors.add_blocker(@walls, by: @pat)
    @footing.add_blocker(@doors, by: @pat)

    direct = @walls.add_blocker(@doors, by: @pat)
    assert_not direct.persisted?
    assert_includes direct.errors.full_messages, "That card already waits on this one, so it cannot block it"

    through = @walls.add_blocker(@footing, by: @pat)
    assert_not through.persisted?
    assert_equal 2, CardDependency.count
  end

  test "a blocker in the finishing column, archived or in the trash no longer blocks" do
    @doors.add_blocker(@walls, by: @pat)
    assert @doors.blocked?

    @walls.move_to(columns(:alpha_done), position: 0, by: @pat)
    assert_not @doors.blocked?
    assert_equal [ [ @walls, true ] ], @doors.reload.blockers_with_state

    @walls.move_to(columns(:alpha_doing), position: 0, by: @pat)
    assert @doors.blocked?

    @walls.archive!(by: @pat)
    assert_not @doors.blocked?
    @walls.restore!(by: @pat)
    assert @doors.blocked?

    @walls.trash!(by: @pat)
    assert_not @doors.blocked?
    assert_empty @doors.blockers_with_state, "a card in the trash is not listed"
  end

  test "a board's chosen finishing column is the one that counts" do
    board = boards(:alpha_board)
    @doors.add_blocker(@footing, by: @pat)
    assert @doors.blocked?

    board.revise(by: @pat, finishing_column_id: columns(:alpha_doing).id)
    assert_not @doors.blocked?, "the footing sits in the column chosen as finishing"
  end

  test "blocked_ids answers for many cards at once" do
    @doors.add_blocker(@walls, by: @pat)
    @footing.add_blocker(cards(:old_permit), by: @pat)

    assert_equal Set[@doors.id], Card.blocked_ids([ @walls.id, @doors.id, @footing.id ])
  end

  test "candidates match the title and leave out itself, its blockers and cards waiting on it" do
    @doors.add_blocker(@walls, by: @pat)
    @footing.add_blocker(@doors, by: @pat)
    other = columns(:alpha_todo).add_card(by: @pat, title: "Hang the shelves")

    assert_equal [ other ], @doors.blocker_candidates("hang").to_a
    assert_empty @doors.blocker_candidates("pour"), "the footing waits on it"
    assert_empty @doors.blocker_candidates("frame"), "already a blocker"
    assert_empty @doors.blocker_candidates("secret"), "another project's card"
    assert_empty @doors.blocker_candidates("old permit"), "archived"
    assert_empty @doors.blocker_candidates(""), "nothing until something is typed"
    assert_empty @doors.blocker_candidates("%"), "a percent sign is a letter, not a wildcard"
  end

  test "revise replaces the whole list and refuses a loop without changing anything" do
    assert @doors.revise(by: @pat, blocked_by_ids: [ @walls.id, @footing.id.to_s ])
    assert_equal [ @footing, @walls ].sort_by(&:id), @doors.reload.blockers.sort_by(&:id)

    assert @doors.revise(by: @pat, blocked_by_ids: [ @footing.id ])
    assert_equal [ @footing ], @doors.reload.blockers.to_a

    assert_not @footing.revise(by: @pat, blocked_by_ids: [ @walls.id, @doors.id ])
    assert_includes @footing.errors.full_messages, "That card already waits on this one, so it cannot block it"
    assert_empty @footing.reload.blockers, "nothing half done"

    assert_not @doors.revise(by: @pat, blocked_by_ids: [ cards(:beta_card).id ])
    assert_includes @doors.errors.full_messages, "Blocked by must be cards in this project"
    assert_equal [ @footing ], @doors.reload.blockers.to_a

    assert @doors.revise(by: @pat, blocked_by_ids: [])
    assert_empty @doors.reload.blockers
  end

  test "someone not on the project cannot change what blocks a card" do
    assert_raises(NotAllowed) { @doors.add_blocker(@walls, by: members(:other)) }
    @doors.add_blocker(@walls, by: @pat)
    assert_raises(NotAllowed) { @doors.remove_blocker(@walls, by: members(:other)) }
    assert_equal [ @walls ], @doors.reload.blockers.to_a
  end

  test "moving a card to another project drops its links and says how many" do
    projects(:beta).memberships.create!(member: @pat)
    @doors.add_blocker(@walls, by: @pat)
    @footing.add_blocker(@doors, by: @pat)

    transfer = Card::Transfer.new(card: @doors, column: columns(:beta_todo), by: @pat)
    transfer.call

    assert_equal 2, transfer.dropped_dependencies
    assert_equal 0, CardDependency.count
    assert_not @footing.blocked?
  end

  test "moving a card within the project, or duplicating it, keeps its links on the original" do
    @doors.add_blocker(@walls, by: @pat)
    other_board = Board.start(project: projects(:alpha), by: @pat, name: "Second")

    transfer = Card::Transfer.new(card: @doors, column: other_board.columns.first, by: @pat)
    transfer.call
    assert_equal 0, transfer.dropped_dependencies
    assert_equal [ @walls ], @doors.reload.blockers.to_a

    copy = Card::Transfer.new(card: @doors, column: columns(:alpha_todo), by: @pat, mode: "duplicate").call
    assert_empty copy.blockers
  end

  test "deleting a card for good takes its links with it" do
    @doors.add_blocker(@walls, by: @pat)
    @walls.trash!(by: @pat)
    @walls.purge!(by: @pat)
    assert_equal 0, CardDependency.count
  end

  test "trashing or restoring a blocker refreshes the boards of the cards it blocks" do
    other_board = Board.start(project: projects(:alpha), by: @pat, name: "Second")
    far = other_board.columns.first.add_card(by: @pat, title: "Order the hinges")
    far.add_blocker(@walls, by: @pat)

    assert_turbo_stream_broadcasts(other_board, count: 1) { @walls.trash!(by: @pat) }
    assert_not far.blocked?
    assert_turbo_stream_broadcasts(other_board, count: 1) { @walls.restore_from_trash!(by: @pat) }
    assert far.blocked?
  end

  test "adding and removing a blocker is recorded on the card, once each" do
    assert_difference -> { Event.for_people.count }, 1 do
      2.times { @doors.add_blocker(@walls, by: @pat) }
      assert_not @walls.add_blocker(@doors, by: @pat).persisted?
    end
    assert_equal [ "blocked", @doors, @walls, @pat ], last_event.values_at(:action, :eventable, :blocker, :actor)

    assert_difference -> { Event.for_people.count }, 1 do
      2.times { @doors.remove_blocker(@walls, by: @pat) }
    end
    assert_equal [ "unblocked", @doors, @walls, @pat ], last_event.values_at(:action, :eventable, :blocker, :actor)
  end

  test "setting the whole list records only what changed, and nothing when refused" do
    @doors.add_blocker(@walls, by: @pat)
    assert_difference -> { Event.for_people.count }, 2 do
      assert @doors.revise(by: @pat, blocked_by_ids: [ @footing.id ])
      assert @doors.revise(by: @pat, blocked_by_ids: [ @footing.id ])
    end
    assert_equal [ [ "blocked", @footing ], [ "unblocked", @walls ] ],
      Event.newest_first.limit(2).map { |event| [ event.action, event.blocker ] }.reverse
    assert_no_difference -> { Event.count } do
      assert_not @footing.revise(by: @pat, blocked_by_ids: [ @doors.id ])
    end
  end

  test "a blocker event is shown only to someone who may see both cards" do
    client = Member.create!(kind: "person", name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    projects(:alpha).memberships.create!(member: client, role: "client")
    @doors.update!(visible_to_clients: true)
    @doors.add_blocker(@walls, by: @pat)
    @doors.remove_blocker(@walls, by: @pat)

    actions = ->(member) { Activity.new(member).events.map(&:action) & %w[ blocked unblocked ] }
    assert_equal %w[ unblocked blocked ], actions.(@pat)
    assert_empty actions.(client)
    @walls.update!(visible_to_clients: true)
    assert_equal %w[ unblocked blocked ], actions.(client)

    @walls.trash!(by: @pat)
    @walls.purge!(by: @pat)
    assert_empty actions.(@pat), "a card gone for good takes the events naming it along"
  end

  private
    def last_event
      Event.newest_first.first.then { |event| { action: event.action, eventable: event.eventable, blocker: event.blocker, actor: event.actor } }
    end
end
