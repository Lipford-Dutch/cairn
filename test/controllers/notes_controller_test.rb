require "test_helper"

class NotesControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier
  include VaultTestHelper

  setup do
    @alpha = projects(:alpha)
    sign_in_as members(:person)
  end

  def vault_order
    css_select("#vault-items > li").map { |li| li["id"] }
  end

  test "the old list of notes sends you to the docs in Docs & Files, with your drafts marked" do
    get project_notes_path(@alpha)
    assert_redirected_to project_vault_path(@alpha, type: "docs")
    follow_redirect!
    assert_equal [ notes(:spec), notes(:decisions), notes(:howto), notes(:pats_draft_note) ].map { dom_id(_1) }, vault_order
    assert_select "##{dom_id(notes(:pats_draft_note))} .badge--draft", "Draft"
    assert_select "##{dom_id(notes(:pats_draft_note))}[data-key]", count: 0
  end

  test "write a doc, edit it, and see who edited it" do
    post project_notes_path(@alpha), params: { note: { title: "Glossary", body: "<ul><li>Sill</li></ul>" } }
    note = Note.order(:id).last
    assert_redirected_to project_note_path(@alpha, note)
    assert_equal "Doc saved.", flash[:notice]

    sign_in_as members(:teammate)
    patch project_note_path(@alpha, note), params: { note: { title: "Glossary", body: "<ul><li>Sill plate</li></ul>" } }
    follow_redirect!
    assert_select ".writing__body li", "Sill plate"
    assert_select ".byline__edited", /Last edited by Sam Teammate/
    assert_select ".breadcrumb a", text: "Docs & Files"
  end

  test "moving a doc keeps to the order Docs & Files shows, files and links included" do
    file = upload_to_project(@alpha, "notes.txt", by: members(:person))
    Vault.reorder!(project: @alpha, folder: nil, by: members(:person),
      keys: [ "file-#{file.id}", "note-#{notes(:spec).id}", "note-#{notes(:decisions).id}", "note-#{notes(:howto).id}" ])

    patch project_note_position_path(@alpha, notes(:howto)), params: { direction: "up" }
    get project_vault_path(@alpha)
    assert_equal [ file, notes(:spec), notes(:howto), notes(:decisions) ].map { dom_id(_1) }, vault_order.first(4)

    patch project_note_position_path(@alpha, notes(:howto)), params: { position: 0 }, as: :json
    get project_vault_path(@alpha)
    assert_equal [ notes(:howto), file, notes(:spec), notes(:decisions) ].map { dom_id(_1) }, vault_order.first(4)

    patch project_note_position_path(@alpha, notes(:howto)), params: { direction: "sideways" }
    assert_response :bad_request
  end

  test "an archived project's docs can be read but not reordered or edited" do
    project = projects(:archived)
    get project_note_path(project, notes(:old_note))
    assert_response :success
    patch project_note_position_path(project, notes(:old_note)), params: { direction: "up" }
    assert_response :forbidden
    patch project_note_path(project, notes(:old_note)), params: { note: { title: "Changed" } }
    assert_response :forbidden
  end

  test "a client reaches the docs, files and links shown to them, and no folders" do
    client = Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    Membership.create!(project: @alpha, member: client, role: "client")
    folder = Folder.make(project: @alpha, by: members(:person), name: "Internal plans")
    shown = Note.write(project: @alpha, by: members(:person), title: "For the client", folder: folder)
    shown.update!(visible_to_clients: true)
    shown_file = upload_to_project(@alpha, "notes.txt", by: members(:person), folder: folder)
    shown_file.update!(visible_to_clients: true)
    hidden_file = upload_to_project(@alpha, "photo.png", by: members(:person))
    hidden_link = ProjectLink.add(project: @alpha, by: members(:person), url: "https://example.com", title: "Team only")

    sign_in_as client
    get project_notes_path(@alpha)
    follow_redirect!
    assert_response :success
    assert_equal [ dom_id(shown) ], vault_order

    get project_vault_path(@alpha)
    assert_equal [ shown, shown_file ].map { dom_id(_1) }.sort, vault_order.sort
    assert_no_match "Internal plans", response.body
    assert_select "##{dom_id(hidden_file)}", count: 0
    assert_select "##{dom_id(hidden_link)}", count: 0
    assert_select "a", text: "+ New", count: 0

    get project_folder_path(@alpha, folder)
    assert_response :not_found
  end
end
