require "test_helper"

class LinkSuggestionsControllerTest < ActionDispatch::IntegrationTest
  test "returns lexxy prompt items filtered by title for a project member" do
    sign_in_as members(:person)
    get project_link_suggestions_path(projects(:alpha), filter: "frame")
    assert_response :ok
    assert_select "lexxy-prompt-item[search=?]", "Frame the walls"
    assert_select "template[type=editor]", text: "[[Frame the walls]]"
  end

  test "a null character in the filter is left out" do
    sign_in_as members(:person)
    get project_link_suggestions_path(projects(:alpha), filter: "fr\0ame")
    assert_response :ok
    assert_select "lexxy-prompt-item[search=?]", "Frame the walls"
  end

  test "returns 404 for someone not on the project" do
    sign_in_as members(:other)
    get project_link_suggestions_path(projects(:alpha))
    assert_response :not_found
  end

  test "clients only receive client-visible items" do
    pat = members(:person)
    client = Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    Membership.create!(project: projects(:alpha), member: client, role: "client")
    shared = columns(:alpha_todo).add_card(by: pat, title: "Client visible beam")
    shared.update!(visible_to_clients: true)
    hidden = columns(:alpha_todo).add_card(by: pat, title: "Team only beam")

    sign_in_as client
    get project_link_suggestions_path(projects(:alpha), filter: "beam")
    assert_response :ok
    assert_select "lexxy-prompt-item[search=?]", shared.title
    assert_select "lexxy-prompt-item[search=?]", hidden.title, count: 0
  end
end
