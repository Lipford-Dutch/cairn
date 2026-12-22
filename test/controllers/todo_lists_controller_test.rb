require "test_helper"

class TodoListsControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @alpha = projects(:alpha)
    sign_in_as members(:person)
  end

  test "the project home shows each list with its progress" do
    get project_path(@alpha)
    assert_select "#project-todo_lists", text: /Punch list/
    assert_select "#project-todo_lists", text: /1 of 4 done/
    assert_select "#project-todo_lists", text: /Shelved/, count: 0
    assert_select ".project-hub__gallery #project-todo_lists"
    assert_select ".project-hub__gallery #project-boards"
    assert_select ".project-hub__gallery #project-messages"
  end

  test "a to-do an agent works on shows its state to the team and not to a client" do
    todo_lists(:punch).update!(visible_to_clients: true)
    assign_agent(todos(:nails))
    paths = [ project_todo_lists_path(@alpha), project_todo_list_path(@alpha, todo_lists(:punch)), project_path(@alpha) ]
    paths.each do |path|
      get path
      assert_response :success, path
    end
    paths.first(2).each do |path|
      get path
      assert_select "##{dom_id(todos(:nails))} .work-status", { text: "Queued" }, path
    end

    @alpha.memberships.create!(member: members(:other), role: "client")
    sign_in_as members(:other)
    paths.drop(1).each do |path|
      get path
      assert_response :success, path
      assert_select ".work-status", { count: 0 }, path
    end
  end

  test "the lists page and a list's page show its to-dos and listen for changes" do
    get project_todo_lists_path(@alpha)
    assert_response :success
    assert_select "#todo-lists article", 2
    assert_select "turbo-cable-stream-source"
    assert_select "meta[name=turbo-refresh-method][content=morph]"

    get project_todo_list_path(@alpha, todo_lists(:punch))
    assert_select "#todos_todo_list_#{todo_lists(:punch).id} li", 3
    assert_select "#completed_todo_list_#{todo_lists(:punch).id}", text: /Sweep up/
  end

  test "start, rename, archive and restore a list" do
    post project_todo_lists_path(@alpha), params: { todo_list: { name: "Inspection" } }
    list = TodoList.find_by!(name: "Inspection")
    assert_redirected_to project_todo_list_path(@alpha, list)

    patch project_todo_list_path(@alpha, list), params: { todo_list: { name: "" } }
    assert_response :unprocessable_entity

    post project_todo_list_archive_path(@alpha, list)
    assert list.reload.archived?
    get project_archived_todo_lists_path(@alpha)
    assert_select "#archived-todo-lists", text: /Inspection/

    delete project_todo_list_archive_path(@alpha, list)
    assert_not list.reload.archived?
  end

  test "add, complete, reopen, edit and move to-dos" do
    post project_todo_list_todos_path(@alpha, todo_lists(:punch)), params: { todo: { title: "Hang doors" } }
    todo = Todo.find_by!(title: "Hang doors")

    post project_todo_completion_path(@alpha, todo)
    assert todo.reload.completed?
    delete project_todo_completion_path(@alpha, todo)
    assert_not todo.reload.completed?

    patch project_todo_path(@alpha, todo), params: { todo: { title: "Hang doors", due_on: "2026-12-10", assignee_ids: [ "", members(:person).id ] } }
    assert_redirected_to project_todo_path(@alpha, todo)
    assert_equal [ members(:person) ], todo.reload.assignees

    patch project_todo_position_path(@alpha, todo), params: { todo_list_id: todo_lists(:later).id, position: 0 }, as: :json
    assert_response :no_content
    assert_equal [ todo, todos(:someday) ], todo_lists(:later).reload.open_todos
  end

  test "a to-do or list from another project is not found through this one" do
    get project_todo_path(@alpha, todos(:hidden))
    assert_response :not_found
    get project_todo_list_path(@alpha, todo_lists(:secret))
    assert_response :not_found
    patch project_todo_position_path(@alpha, todos(:nails)), params: { todo_list_id: todo_lists(:secret).id }, as: :json
    assert_response :not_found
    assert_equal todo_lists(:punch), todos(:nails).reload.todo_list
  end

  test "an archived project's lists can be read but not changed" do
    project = projects(:archived)
    get project_todo_list_path(project, todo_lists(:old))
    assert_response :success
    assert_select "main form", count: 0 # the header keeps search and "Sign out"

    post project_todo_completion_path(project, todos(:stale))
    assert_response :forbidden
    post project_todo_list_todos_path(project, todo_lists(:old)), params: { todo: { title: "Late" } }
    assert_response :forbidden
    get edit_project_todo_list_path(project, todo_lists(:old))
    assert_response :forbidden
    assert_not todos(:stale).reload.completed?
  end

  test "to-do rail renders inline assignee picker and updates assignees" do
    project = projects(:alpha)
    todo = todos(:nails)

    get project_todo_path(project, todo)
    assert_response :success
    assert_select "#todo-assignees details.assignee-picker"
    assert_select "#todo-assignees input[type='checkbox'][name='todo[assignee_ids][]'][value='#{members(:teammate).id}']"

    patch project_todo_path(project, todo), params: { todo: { assignee_ids: [ "", members(:teammate).id ] } }
    assert_redirected_to project_todo_path(project, todo)
    assert_equal [ members(:teammate).id ], todo.reload.assignee_ids
  end

  test "to-do and to-do list drag handles are focusable keyboard buttons" do
    project = projects(:alpha)
    get project_todo_lists_path(project)
    assert_response :success
    assert_select "button.drag-handle[data-todo-handle][data-action='keydown->todo-sortable#moveWithKeys']"
    assert_select "button.drag-handle[data-list-handle][data-action='keydown->todo-sortable#moveWithKeys']"
  end

  test "to-do list pages do not run queries per to-do" do
    list = TodoList.start(project: @alpha, by: members(:person), name: "Scale list")
    5.times { |i| list.add_todo(by: members(:person), title: "Small #{i}", notes: "<p>Note #{i}</p>") }

    small_show = count_queries { get project_todo_list_path(@alpha, list) }
    small_index = count_queries { get project_todo_lists_path(@alpha) }

    20.times { |i| list.add_todo(by: members(:person), title: "Extra #{i}", notes: "<p>Extra note #{i}</p>") }

    large_show = count_queries { get project_todo_list_path(@alpha, list) }
    large_index = count_queries { get project_todo_lists_path(@alpha) }

    assert_operator large_show - small_show, :<=, 2, "show queries grew from #{small_show} to #{large_show}"
    assert_operator large_index - small_index, :<=, 2, "index queries grew from #{small_index} to #{large_index}"
  end

  test "completed to-dos show the last 20 with Show all" do
    list = TodoList.start(project: @alpha, by: members(:person), name: "Archive check")
    25.times do |i|
      todo = list.add_todo(by: members(:person), title: "Done item #{i}")
      todo.complete!(by: members(:person))
    end

    get project_todo_list_path(@alpha, list)
    assert_response :success
    assert_select "#completed_todo_list_#{list.id} li.todo", 20
    assert_select "#completed_todo_list_#{list.id} a", text: "Show all 25 completed"

    get project_todo_list_path(@alpha, list, completed: "all")
    assert_response :success
    assert_select "details#completed_todo_list_#{list.id}[open] li.todo", 25
    assert_select "#completed_todo_list_#{list.id} a", text: /Show all/, count: 0
  end

  private
    def count_queries
      count = 0
      callback = ->(_name, _start, _finish, _id, payload) do
        count += 1 unless payload[:cached] || payload[:name] == "SCHEMA"
      end
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
      count
    end
end
