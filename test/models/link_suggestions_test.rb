require "test_helper"

# Items offered by the editor's [[ link prompt: cards, docs, messages and
# to-dos in one project, filtered by title and gated by Access.
class LinkSuggestionsTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @alpha = projects(:alpha)
  end

  def titles(query = nil, member: @pat, project: @alpha)
    LinkSuggestions.new(member, project, query).items.map(&:title)
  end

  test "lists cards, docs, messages and to-dos in the project and filters by title" do
    card = columns(:alpha_todo).add_card(by: @pat, title: "Cedar siding plan")
    doc = Note.write(project: @alpha, by: @pat, title: "Cedar fasteners doc", body: "<p>Stainless</p>")
    message = Message.write(project: @alpha, by: @pat, title: "Cedar delivery notice", body: "<p>Friday</p>")
    todo = todo_lists(:punch).add_todo(by: @pat, title: "Order cedar trim")

    items = LinkSuggestions.new(@pat, @alpha, "cedar").items
    assert_equal [ card.title, doc.title, message.title, todo.title ].to_set, items.map(&:title).to_set
    assert_equal %w[ Card Doc Message To-do ].to_set, items.map(&:kind).to_set

    assert_equal [ "Cedar siding plan" ], titles("cedar siding")
  end

  test "hides drafts of other members, trashed items and other projects" do
    draft = Note.write(project: @alpha, by: @pat, title: "Private timber draft", body: "<p>x</p>", draft: true)
    trashed = columns(:alpha_todo).add_card(by: @pat, title: "Trashed timber card")
    trashed.trash!(by: @pat)
    columns(:beta_todo).add_card(by: members(:other), title: "Beta timber card")

    assert_includes titles("timber", member: @pat), draft.title
    assert_not_includes titles("timber", member: @sam), draft.title
    assert_not_includes titles("timber", member: @pat), trashed.title
    assert_not_includes titles("timber", member: @pat), "Beta timber card"
  end

  test "clients only see items shown to clients" do
    client = Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    Membership.create!(project: @alpha, member: client, role: "client")

    team_card = columns(:alpha_todo).add_card(by: @pat, title: "Spruce internal card")
    client_card = columns(:alpha_todo).add_card(by: @pat, title: "Spruce shared card")
    client_card.update!(visible_to_clients: true)

    team_doc = Note.write(project: @alpha, by: @pat, title: "Spruce internal doc", body: "<p>x</p>")
    client_doc = Note.write(project: @alpha, by: @pat, title: "Spruce shared doc", body: "<p>x</p>")
    client_doc.update!(visible_to_clients: true)

    found = titles("spruce", member: client)
    assert_includes found, client_card.title
    assert_includes found, client_doc.title
    assert_not_includes found, team_card.title
    assert_not_includes found, team_doc.title
  end

  test "non-members see nothing and wildcards are matched literally" do
    assert_empty titles("", member: members(:other), project: @alpha)
    assert_not_includes titles("%"), cards(:frame_walls).title
  end
end
