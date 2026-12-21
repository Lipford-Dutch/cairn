require "test_helper"

# The command palette (v0.2): quick actions, projects pinned first, boards,
# lists and indexed items, all through Access.
class CommandPaletteTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
  end

  def titles(query, member: @pat)
    CommandPalette.new(member, query).items.map(&:title)
  end

  test "with nothing typed it offers create actions, navigation actions, pinned and recent projects and bookmarks" do
    projects(:alpha).pin!(by: @pat)
    Bookmark.add!(cards(:frame_walls), by: @pat)
    palette = CommandPalette.new(@pat, "")

    assert_equal [ "Create", "Actions", "Pinned", "Bookmarks" ], palette.groups.keys
    assert_equal CommandPalette::CREATE_ACTIONS.map(&:first), palette.groups["Create"].map(&:title)
    assert_equal CommandPalette::ACTIONS.map(&:first), palette.groups["Actions"].map(&:title)
    assert_includes palette.groups["Actions"].map(&:title), "Calendar"
    assert_equal [ "Alpha Build" ], palette.groups["Pinned"].map(&:title)
    assert_equal [ "Frame the walls" ], palette.groups["Bookmarks"].map(&:title)
    assert_equal "/projects/#{projects(:alpha).id}", palette.groups["Pinned"].first.path
  end

  test "unpinned projects are offered as recent ones, archived ones are not" do
    assert_equal [ "Alpha Build" ], CommandPalette.new(@pat, nil).groups["Projects"].map(&:title)
  end

  test "typing matches actions, projects, boards, lists and indexed items" do
    cards(:frame_walls).revise(by: @pat, title: "Build the frame")
    palette = CommandPalette.new(@pat, "buil")
    groups = palette.groups.transform_values { |items| items.map(&:title) }

    assert_equal [ "Alpha Build" ], groups["Projects"]
    assert_equal [ "Build Board" ], groups["Boards"]
    assert_equal [ "Build the frame" ], groups["Items"]
    assert_equal [ "Search everything for “buil”" ], groups["Search"]
    assert_equal "/search?q=buil", palette.groups["Search"].first.path
    assert_equal [ "My notes" ], titles("notes").first(1)
    assert_includes titles("punch"), "Punch list"
  end

  test "pinned projects come first among matches" do
    other = Project.start(by: @pat, name: "Alpha Two")
    other.pin!(by: @pat)
    assert_equal [ "Alpha Two", "Alpha Build" ], CommandPalette.new(@pat, "alpha").groups["Projects"].map(&:title)
  end

  test "nothing is offered from a project the member is not on" do
    cards(:beta_card).revise(by: members(:other), title: "Secret frame")
    found = titles("secret") + titles("frame")
    assert_not_includes found, "Beta Secret"
    assert_not_includes found, "Secret Board"
    assert_not_includes found, "Secret frame"
    assert_not_includes found, "Secret list"
    assert_includes titles("secret", member: members(:other)), "Beta Secret"
  end

  test "someone else's draft is not offered" do
    messages(:pats_draft).revise(by: @pat, title: "Draft plan")
    assert_includes titles("draft plan"), "Draft plan"
    assert_not_includes titles("draft plan", member: members(:teammate)), "Draft plan"
  end

  test "a removed member is offered no projects or items" do
    palette = CommandPalette.new(members(:removed), "alpha")
    assert_empty palette.items.reject { |item| item.group == "Actions" || item.group == "Search" }
  end

  test "an agent is not offered starting a project" do
    assert_not_includes titles("", member: members(:pats_agent)), "Start a project"
  end

  test "typed wildcards are matched as text" do
    assert_not_includes titles("%"), "Alpha Build"
    assert_not_includes titles("_"), "Alpha Build"
  end

  test "a query that is not text is treated as empty" do
    assert_equal "", CommandPalette.new(@pat, [ "x" ]).query
  end

  test "trashed items do not appear in command palette bookmarks or search" do
    card = cards(:frame_walls)
    card.revise(by: @pat, title: "UniqueTrashedCard")
    Bookmark.add!(card, by: @pat)
    assert_includes titles(""), "UniqueTrashedCard"
    assert_includes titles("UniqueTrashedCard"), "UniqueTrashedCard"

    card.trash!(by: @pat)
    assert_not_includes titles(""), "UniqueTrashedCard"
    assert_not_includes titles("UniqueTrashedCard"), "UniqueTrashedCard"
  end

  test "quick-create asks for the project with the current project first, then board or list" do
    second = Project.start(by: @pat, name: "Zeta Garage")
    second.pin!(by: @pat)

    doc_palette = CommandPalette.new(@pat, "", create: "doc", project_id: projects(:alpha).id)
    assert_equal [ "Alpha Build", "Zeta Garage" ], doc_palette.items.map(&:title)
    assert_equal "Current project", doc_palette.items.first.detail
    assert_equal "/projects/#{projects(:alpha).id}/notes/new", doc_palette.items.first.path
    assert_not doc_palette.items.first.step

    message_palette = CommandPalette.new(@pat, "", create: "message", project_id: second.id)
    assert_equal [ "Zeta Garage", "Alpha Build" ], message_palette.items.map(&:title)
    assert_equal "/projects/#{second.id}/messages/new", message_palette.items.first.path

    card_projects = CommandPalette.new(@pat, "", create: "card", project_id: projects(:alpha).id)
    assert card_projects.items.first.step
    card_boards = CommandPalette.new(@pat, "", create: "card", project_id: projects(:alpha).id, target_project_id: projects(:alpha).id)
    assert_equal [ "Build Board" ], card_boards.items.map(&:title)
    assert card_boards.items.first.step

    card_form = CommandPalette.new(@pat, "", create: "card", project_id: projects(:alpha).id,
      target_project_id: projects(:alpha).id, board_id: boards(:alpha_board).id)
    assert card_form.form?
    assert_equal boards(:alpha_board), card_form.target_board

    todo_lists = CommandPalette.new(@pat, "", create: "todo", project_id: projects(:alpha).id, target_project_id: projects(:alpha).id)
    assert_includes todo_lists.items.map(&:title), "Punch list"
    todo_form = CommandPalette.new(@pat, "", create: "todo", project_id: projects(:alpha).id,
      target_project_id: projects(:alpha).id, todo_list_id: todo_lists(:punch).id)
    assert todo_form.form?
    assert_equal todo_lists(:punch), todo_form.target_todo_list
  end

  test "clients are not offered quick-create actions and cannot target projects they cannot change" do
    client = Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    Membership.create!(project: projects(:alpha), member: client, role: "client")

    palette = CommandPalette.new(client, "")
    assert_nil palette.groups["Create"]

    create_palette = CommandPalette.new(client, "", create: "card", target_project_id: projects(:alpha).id, board_id: boards(:alpha_board).id)
    assert_empty create_palette.items
    assert_not create_palette.form?
  end
end
