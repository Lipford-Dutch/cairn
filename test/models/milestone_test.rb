require "test_helper"

class MilestoneTest < ActiveSupport::TestCase
  setup do
    @project = projects(:alpha)
    @pat = members(:person)
    @other = members(:other)
  end

  test "start, revise, and remove respect access and validations" do
    milestone = Milestone.start(project: @project, by: @pat, name: "  v0.5.0 Launch  ", due_on: Date.new(2026, 12, 30))
    assert milestone.persisted?
    assert_equal "v0.5.0 Launch", milestone.name
    assert_equal Date.new(2026, 12, 30), milestone.due_on

    assert_not milestone.revise(by: @pat, due_on: "2026-02-30")
    assert_equal Date.new(2026, 12, 30), milestone.reload.due_on

    assert milestone.revise(by: @pat, name: "v0.5.0 Release", due_on: nil)
    assert_equal "v0.5.0 Release", milestone.reload.name
    assert_nil milestone.due_on

    assert_raises(NotAllowed) { Milestone.start(project: @project, by: @other, name: "Nope") }
    assert_raises(NotAllowed) { milestone.revise(by: @other, name: "Nope") }
    assert_raises(NotAllowed) { milestone.remove(by: @other) }

    milestone.remove(by: @pat)
    assert_not Milestone.exists?(milestone.id)
  end

  test "ordered lists dated milestones earliest first then undated by name" do
    undated_b = Milestone.start(project: @project, by: @pat, name: "Zeta")
    undated_a = Milestone.start(project: @project, by: @pat, name: "Alpha")
    later = Milestone.start(project: @project, by: @pat, name: "Later", due_on: Date.new(2027, 2, 1))
    sooner = Milestone.start(project: @project, by: @pat, name: "Sooner", due_on: Date.new(2027, 1, 15))

    assert_equal [ sooner, later, undated_a, undated_b ], @project.milestones.ordered.to_a
  end

  test "progress counts cards by the one finishing-column rule and active to-do lists" do
    board = boards(:alpha_board)
    todo_col = columns(:alpha_todo)
    doing_col = columns(:alpha_doing)
    done_col = columns(:alpha_done)

    milestone = Milestone.start(project: @project, by: @pat, name: "Q1 Release", due_on: Date.new(2026, 12, 28))
    card_open = todo_col.add_card(by: @pat, title: "Open card")
    card_done = done_col.add_card(by: @pat, title: "Done card")
    card_archived = todo_col.add_card(by: @pat, title: "Archived card")
    assert card_open.revise(by: @pat, milestone_id: milestone.id)
    assert card_done.revise(by: @pat, milestone_id: milestone.id)
    assert card_archived.revise(by: @pat, milestone_id: milestone.id)
    card_archived.archive!(by: @pat)

    list = TodoList.start(project: @project, by: @pat, name: "Release checklist", milestone_id: milestone.id)
    t1 = list.add_todo(by: @pat, title: "Tag release")
    t2 = list.add_todo(by: @pat, title: "Publish notes")
    t1.complete!(by: @pat)

    progress = milestone.progress
    assert_equal 1, progress.cards_done
    assert_equal 2, progress.cards_total
    assert_equal 1, progress.todos_done
    assert_equal 2, progress.todos_total
    assert_equal 2, progress.done
    assert_equal 4, progress.total
    assert_equal 50, progress.percent

    # Custom finishing column overrides default Done column.
    assert board.revise(by: @pat, finishing_column_id: doing_col.id)
    card_open.move_to(doing_col, position: 0, by: @pat)
    progress = milestone.progress
    assert_equal 1, progress.cards_done
    assert_equal 2, progress.cards_total
    assert_equal 2, progress.done
    assert_equal 4, progress.total

    # Deleting the milestone leaves cards and lists intact, unassigned.
    milestone.remove(by: @pat)
    assert_nil card_open.reload.milestone_id
    assert_nil list.reload.milestone_id
    assert t2.reload.present?
  end

  test "cards and to-do lists reject milestones from another project" do
    beta_milestone = Milestone.start(project: projects(:beta), by: @other, name: "Beta target")

    card = cards(:frame_walls)
    assert_not card.revise(by: @pat, milestone_id: beta_milestone.id)
    assert_includes card.errors[:milestone], "must belong to this project"

    list = todo_lists(:punch)
    assert_not list.revise(by: @pat, milestone_id: beta_milestone.id)
    assert_includes list.errors[:milestone], "must belong to this project"
  end

  test "bulk assigns and clears milestones on cards" do
    milestone = Milestone.start(project: @project, by: @pat, name: "Sprint 1")
    c1 = cards(:frame_walls)
    c2 = cards(:hang_doors)

    count = Card::Bulk.new(cards: [ c1, c2 ], by: @pat).apply("milestone", milestone_id: milestone.id)
    assert_equal 2, count
    assert_equal milestone.id, c1.reload.milestone_id
    assert_equal milestone.id, c2.reload.milestone_id

    count = Card::Bulk.new(cards: [ c1, c2 ], by: @pat).apply("milestone", milestone_id: "")
    assert_equal 2, count
    assert_nil c1.reload.milestone_id
    assert_nil c2.reload.milestone_id

    beta_milestone = Milestone.start(project: projects(:beta), by: @other, name: "Other")
    assert_raises(ArgumentError) do
      Card::Bulk.new(cards: [ c1 ], by: @pat).apply("milestone", milestone_id: beta_milestone.id)
    end
  end

  test "transfer clears milestone across projects and preserves it within the same project" do
    milestone = Milestone.start(project: @project, by: @pat, name: "Alpha M1")
    card = cards(:frame_walls)
    assert card.revise(by: @pat, milestone_id: milestone.id)

    other_board = Board.start(project: @project, by: @pat, name: "Second board")
    copy = Card::Transfer.new(card: card, column: other_board.columns.first, by: @pat, mode: "duplicate").call
    assert_equal milestone.id, copy.milestone_id

    beta_board = Board.start(project: projects(:beta), by: @other, name: "Beta board")
    projects(:beta).add_member!(@pat, by: @other)
    moved = Card::Transfer.new(card: copy, column: beta_board.columns.first, by: @pat, mode: "move").call
    assert_nil moved.reload.milestone_id
  end

  test "dated milestones appear on Calendar::Grid and Calendar::Ics" do
    target_date = Date.current + 3.days
    dated = Milestone.start(project: @project, by: @pat, name: "Ship v0.5", due_on: target_date)
    Milestone.start(project: @project, by: @pat, name: "Undated target")

    grid = Calendar::Grid.new(@pat, start_date: Date.current, project: @project)
    items = grid.items_on(target_date)
    milestone_item = items.find(&:milestone?)
    assert milestone_item
    assert_equal "Ship v0.5", milestone_item.title
    assert_equal dated, milestone_item.record

    filtered = Calendar::Grid.new(@pat, start_date: Date.current, project: @project, filter: "milestones")
    assert_equal [ dated ], filtered.items_on(target_date).map(&:record)

    feed, = CalendarFeed.issue!(member: @pat, project: @project)
    ics = Calendar::Ics.new(feed).render
    assert_includes ics, "UID:cairn-milestone-#{dated.id}@cairn"
    assert_includes ics, "SUMMARY:[Milestone] Ship v0.5"
  end
end
