require "test_helper"

# The pages across projects (M7) show only what the member signed in can see.
# Routes under a project are walked by ProjectIsolationTest too.
class OverviewPagesTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @quinn = members(:other)
    columns(:beta_todo).add_card(by: @quinn, title: "Beta plans")
    cards(:beta_card).comment(by: @quinn, body: "<p>Secret talk</p>")
    sign_in_as @pat
  end

  test "what is next shows your projects' boards and not others'" do
    get overview_path
    assert_response :success
    assert_select "#next_#{ActionView::RecordIdentifier.dom_id(projects(:alpha))}" do
      assert_select ".next-column", text: /Doing\s*1/
      assert_select ".next-card a", text: "Pour the footing"
    end
    assert_no_match(/Beta Secret|Secret Board|Old Job/, response.body)
  end

  test "my assignments lists each kind with a link to it" do
    get assignments_path
    assert_response :success
    assert_select ".assignment a[href=?]", project_card_path(projects(:alpha), cards(:pour_footing))
    assert_select ".assignment a[href=?]", project_card_path(projects(:alpha), cards(:frame_walls)), text: "Cut the studs"
    assert_select ".assignment a[href=?]", project_todo_path(projects(:alpha), todos(:paint))
  end

  test "the combined activity feed leaves out projects you are not on" do
    cards(:frame_walls).move_to(columns(:alpha_doing), position: 0, by: members(:teammate))
    get activity_path
    assert_response :success
    assert_select ".event", text: /Sam Teammate moved Frame the walls to Doing/
    assert_no_match(/Beta plans|Secret talk|Beta Secret/, response.body)
  end

  test "a cursor that is not one value starts the feeds and the inbox from the newest" do
    todos(:nails).complete!(by: @pat)
    [ activity_path, project_activity_path(projects(:alpha)), inbox_path ].each do |path|
      [ { before: [ "1" ] }, { before: { id: "1" } } ].each do |query|
        get path, params: query
        assert_response :success, "#{path} #{query}"
      end
    end
    get activity_path, params: { before: [ "1" ] }
    assert_select ".event", text: /completed Buy nails/
  end

  test "a project's feed and the project home show its activity" do
    todos(:nails).complete!(by: @pat)
    get project_activity_path(projects(:alpha))
    assert_select ".event", text: /Pat Person completed Buy nails/
    get project_path(projects(:alpha))
    assert_select "#project-activity .event", text: /completed Buy nails/
  end

  test "mentions redirect to the inbox mentions filter" do
    perform_enqueued_jobs do
      cards(:frame_walls).comment(by: members(:teammate), body: "<p>Ask #{mention(@pat)}</p>")
    end
    get mentions_path
    assert_redirected_to inbox_path(filter: "mentions")
    follow_redirect!
    assert_response :success
    assert_select ".inbox-item", text: /Sam Teammate mentioned you in a comment/
  end

  test "signed out, every page asks for sign-in" do
    sign_out
    [ overview_path, assignments_path, mentions_path, activity_path ].each do |path|
      get path
      assert_redirected_to new_session_path
    end
  end
end
