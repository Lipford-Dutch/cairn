require "test_helper"

# The cross-project page for 30 projects takes no more queries than for 3:
# nothing is loaded one project, board or card at a time.
class OverviewQueriesTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    sign_in_as @pat
  end

  def add_projects(count)
    count.times do |i|
      project = Project.start(by: @pat, name: "Job #{Project.count}")
      board = Board.start(project: project, by: @pat, name: "Board #{i}")
      doing = board.columns.second
      2.times do |n|
        card = doing.add_card(by: @pat, title: "Card #{i}.#{n}")
        assert card.revise(by: @pat, assignee_ids: [ @pat.id ], due_on: Date.current + n)
        card.add_step(by: @pat, title: "Step one", assignee_id: @pat.id)
        card.add_step(by: @pat, title: "Step two")
      end
      board.columns.first.add_card(by: @pat, title: "Waiting #{i}")
      list = TodoList.start(project: project, by: @pat, name: "List #{i}")
      list.add_todo(by: @pat, title: "To-do #{i}", due_on: Date.yesterday, assignee_ids: [ @pat.id ])
      project.pin!(by: @pat) if i.even?
    end
  end

  def queries_to_load(path)
    count = 0
    counter = lambda do |*, payload|
      next if payload[:cached] || payload[:name].in?(%w[ SCHEMA TRANSACTION ])

      count += 1
    end
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get path }
    assert_response :success
    count
  end

  test "what is next for 30 projects takes no more queries than for 3" do
    add_projects(2)
    few = queries_to_load(overview_path)
    add_projects(28)
    many = queries_to_load(overview_path)
    assert_select ".next-row", 31 # with Alpha from the fixtures
    assert_select ".next-card", 61
    assert_select ".next-card__step", text: /Step one/, count: 60
    assert_operator many, :<=, few, "3 projects took #{few} queries, 31 took #{many}"
  end

  test "my assignments for 30 projects takes no more queries than for 3" do
    add_projects(2)
    few = queries_to_load(assignments_path)
    few_due = queries_to_load(assignments_path(group: "due"))
    add_projects(28)
    many = queries_to_load(assignments_path)
    many_due = queries_to_load(assignments_path(group: "due"))
    assert_select "#assignments_due_overdue"
    assert_operator many, :<=, few, "3 projects took #{few} queries, 31 took #{many}"
    assert_operator many_due, :<=, few_due, "3 projects (due) took #{few_due} queries, 31 took #{many_due}"
  end
end
