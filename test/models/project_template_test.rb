require "test_helper"
require Rails.root.join("db/migrate/20261221181528_merge_notes_tool_into_docs_and_files")

class ProjectTemplateTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @template = projects(:alpha)
  end

  test "enabled tools are nil for all, and keep only known tools in order" do
    project = projects(:alpha)
    assert_nil project.enabled_tools
    assert project.tool_enabled?(:boards)

    assert project.revise(by: @pat, enabled_tools: %w[ notes boards bogus ])
    assert_equal %w[ boards vault ], project.reload.enabled_tools
    assert project.tool_enabled?("notes")
    assert project.tool_enabled?(:vault)
    assert_not project.tool_enabled?(:todos)

    project.revise(by: @pat, enabled_tools: Project::TOOLS.reverse)
    assert_nil project.reload.enabled_tools
  end

  test "the Notes tool is Docs & Files now, and the migration moves projects over" do
    alpha, beta = projects(:alpha), projects(:beta)
    Project.where(id: alpha.id).update_all([ "enabled_tools = ?", %w[ boards notes ].to_json ])
    Project.where(id: beta.id).update_all([ "enabled_tools = ?", %w[ notes vault messages ].to_json ])
    assert alpha.reload.tool_enabled?(:vault)
    assert_not_includes Project::TOOLS, "notes"

    ActiveRecord::Migration.suppress_messages { MergeNotesToolIntoDocsAndFiles.new.up }
    assert_equal %w[ boards vault ], alpha.reload.enabled_tools
    assert_equal %w[ vault messages ], beta.reload.enabled_tools
    assert beta.tool_enabled?(:vault)
  end

  test "marking a template needs change access" do
    @template.mark_as_template(by: @pat)
    assert @template.reload.template?
    assert_raises(NotAllowed) { projects(:beta).mark_as_template(by: @pat) }
  end

  test "starting from a template copies its structure and starter content" do
    @template.mark_as_template(by: @pat)
    @template.update!(enabled_tools: %w[ boards todos vault ])
    Label.create_for(project: @template, by: @pat, name: "Urgent", color: "coral")
    group = TodoGroup.start(todo_list: todo_lists(:punch), by: @pat, name: "Upstairs")
    todos(:trim).revise(by: @pat, todo_group_id: group.id)

    project = Project.start(by: @pat, name: "New build", template: @template)
    assert project.persisted?

    assert_equal %w[ boards todos vault ], project.enabled_tools
    assert_equal [ "Urgent" ], project.labels.map(&:name)
    board = Board.find_by!(project: project, name: "Build Board")
    assert_equal [ "To do", "Doing", "Done" ], board.columns.map(&:name)
    assert_equal 0, board.cards.count

    list = TodoList.find_by!(project: project, name: todo_lists(:punch).name)
    assert_equal [ "Buy nails", "Paint the door", "Fit the trim" ], list.todos.map(&:title)
    assert list.todos.none?(&:completed?)
    assert_equal [ "Upstairs" ], list.todo_groups.map(&:name)
    assert_equal "Upstairs", list.todos.find_by(title: "Fit the trim").todo_group.name

    assert_equal [ "Spec", "Decisions", "How-to" ], project.notes.published.ordered.map(&:title)
    assert project.notes.all? { |note| note.author == @pat }
    assert_includes project.messages.published.map(&:title), "Kickoff"
    assert_not_includes project.notes.map(&:title), "Pat draft note"
    assert_not_includes project.messages.map(&:title), "Pat draft message"
    assert_equal [ @pat ], project.members.to_a
  end

  test "a template you cannot see, or a project that is not a template, cannot be started from" do
    projects(:beta).update!(template: true)
    assert_raises(NotAllowed) { Project.start(by: @pat, name: "Nope", template: projects(:beta)) }
    assert_raises(NotAllowed) { Project.start(by: @pat, name: "Nope", template: projects(:alpha)) }
  end

  test "a client on a template cannot start a project from it" do
    @template.mark_as_template(by: @pat)
    client = members(:other)
    @template.memberships.create!(member: client, role: "client")
    assert_no_difference -> { Project.count } do
      assert_raises(NotAllowed) { Project.start(by: client, name: "Mine now", template: @template) }
    end
    project = Project.start(by: client, name: "Empty")
    assert_raises(NotAllowed) { Project::TemplateCloner.new(@template, into: project, by: client).clone! }
    assert_equal 0, TodoList.where(project: project).count
  end

  test "the install's owner may still start from any template" do
    @template.mark_as_template(by: @pat)
    assert Project.start(by: members(:owner), name: "From the owner", template: @template).persisted?
  end

  test "trashed to-dos are not copied" do
    @template.mark_as_template(by: @pat)
    todos(:nails).trash!(by: @pat)
    project = Project.start(by: @pat, name: "New build", template: @template)
    assert_equal [ "Paint the door", "Fit the trim" ], TodoList.find_by!(project: project, name: "Punch list").todos.map(&:title)
  end
end
