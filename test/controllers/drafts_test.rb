require "test_helper"

# A draft message or note is seen only by its author. This walks every route
# of messages and notes that names a record, as another member of the same
# project and as the install's owner, and checks the lists and project home.
class DraftsTest < ActionDispatch::IntegrationTest
  DRAFTS = { "message" => :pats_draft, "note" => :pats_draft_note }.freeze

  def record_routes
    Rails.application.routes.routes.filter_map do |route|
      names = route.path.required_names
      next unless route.verb.present? && names.include?("project_id")

      kind = DRAFTS.keys.find { |k| names.include?("#{k}_id") || (route.defaults[:controller] == k.pluralize && names.include?("id")) }
      [ route, kind ] if kind
    end
  end

  def draft(kind)
    kind == "message" ? messages(DRAFTS[kind]) : notes(DRAFTS[kind])
  end

  def path_for(route, kind)
    record = draft(kind)
    route.path.spec.to_s.sub("(.:format)", "").gsub(/:(\w+)/) { $1 == "project_id" ? record.project_id.to_s : record.id.to_s }
  end

  def snapshot
    [ messages(:pats_draft).reload.attributes, notes(:pats_draft_note).reload.attributes,
      messages(:pats_draft).body.body.to_html, notes(:pats_draft_note).body.body.to_html ]
  end

  test "every message and note route is checked" do
    assert_operator record_routes.size, :>=, 9
  end

  test "the author reaches their draft" do
    sign_in_as members(:person)
    get project_message_path(projects(:alpha), messages(:pats_draft))
    assert_response :success
    get edit_project_note_path(projects(:alpha), notes(:pats_draft_note))
    assert_response :success
  end

  test "another member and the owner get not found from every route, and change nothing" do
    before = snapshot
    [ members(:teammate), members(:owner) ].each do |member|
      sign_in_as member
      record_routes.each do |route, kind|
        path = path_for(route, kind)
        process route.verb.downcase.to_sym, path,
          params: { direction: "up", publish: "1", kind => { title: "Taken", body: "<p>Taken</p>" } }
        assert_response :not_found, "#{member.name}: #{route.verb} #{path} answered #{response.status}"
      end
    end
    assert_equal before, snapshot
  end

  test "drafts are in no list or page another member sees" do
    [ members(:teammate), members(:owner) ].each do |member|
      sign_in_as member
      [ project_path(projects(:alpha)), project_messages_path(projects(:alpha)), project_vault_path(projects(:alpha)),
        project_vault_path(projects(:alpha), type: "docs") ].each do |path|
        get path
        assert_response :success
        assert_no_match(/Pat draft|Secret (draft|note) words|draft only you can see/, response.body, "#{member.name} at #{path}")
      end
    end
  end
end
