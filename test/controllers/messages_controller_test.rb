require "test_helper"

class MessagesControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @alpha = projects(:alpha)
    sign_in_as members(:person)
  end

  test "the board lists pinned messages first, then newest first, and the member's drafts" do
    get project_messages_path(@alpha)
    assert_response :success
    assert_select "#pinned-messages ##{dom_id(messages(:rules))}"
    assert_select "#messages ##{dom_id(messages(:kickoff))}"
    assert_select "#message-drafts ##{dom_id(messages(:pats_draft))}"
    assert_select "body", text: /Beta news/, count: 0
  end

  test "the list shows thirty at a time, with older ones a page on" do
    stamp = 1.year.ago
    32.times do |i|
      message = Message.write(project: @alpha, by: members(:person), title: "Update #{i}")
      message.update_column(:published_at, stamp + i.minutes)
    end
    get project_messages_path(@alpha)
    assert_select "#messages > li", MessagesController::PER_PAGE
    assert_select "a#messages-older[href=?]", project_messages_path(@alpha, page: 2)

    get project_messages_path(@alpha, page: 2)
    assert_select "#messages > li", 3
    assert_select "#messages", text: /Update 0/
    assert_select "#pinned-messages", 0
    assert_select "a#messages-older", 0
    assert_select "a[rel=prev]", "Newer messages"
  end

  test "post a message and read it" do
    assert_difference("Message.count") do
      post project_messages_path(@alpha), params: { message: { title: "Delivery", body: "<p>Trusses <b>Friday</b></p>" } }
    end
    message = Message.order(:id).last
    assert_redirected_to project_message_path(@alpha, message)
    assert_not message.draft?
    follow_redirect!
    assert_select "h1", "Delivery"
    assert_select ".writing__body b", "Friday"
    assert_select ".byline", /By Pat Person/
  end

  test "save as draft" do
    post project_messages_path(@alpha), params: { draft: "Save as draft", message: { title: "Thinking", body: "<p>Maybe</p>" } }
    assert Message.order(:id).last.draft?
    follow_redirect!
    assert_select ".badge--draft"
  end

  test "a bad title re-renders the form" do
    assert_no_difference("Message.count") { post project_messages_path(@alpha), params: { message: { title: " " } } }
    assert_response :unprocessable_entity
    assert_select ".form-errors"
  end

  test "edit shows who last edited and when" do
    sign_in_as members(:teammate)
    patch project_message_path(@alpha, messages(:kickoff)), params: { message: { title: "Kickoff, revised", body: "<p>New</p>" } }
    assert_redirected_to project_message_path(@alpha, messages(:kickoff))
    follow_redirect!
    assert_select ".byline", /By Pat Person/
    assert_select ".byline__edited", /Last edited by Sam Teammate/
  end

  test "publish a draft from its edit form" do
    patch project_message_path(@alpha, messages(:pats_draft)), params: { publish: "Publish", message: { title: "Now public" } }
    assert_not messages(:pats_draft).reload.draft?
  end

  test "pin and unpin" do
    post project_message_pin_path(@alpha, messages(:kickoff))
    assert_redirected_to project_message_path(@alpha, messages(:kickoff))
    assert messages(:kickoff).reload.pinned?
    delete project_message_pin_path(@alpha, messages(:kickoff))
    assert_not messages(:kickoff).reload.pinned?
  end

  test "an archived project's messages can be read but not changed" do
    old = messages(:old_news)
    project = projects(:archived)
    get project_message_path(project, old)
    assert_response :success
    assert_select "a", text: "Edit", count: 0
    assert_select "button", text: /Pin/, count: 0

    get new_project_message_path(project)
    assert_response :forbidden
    post project_messages_path(project), params: { message: { title: "Late" } }
    assert_response :forbidden
    get edit_project_message_path(project, old)
    assert_response :forbidden
    patch project_message_path(project, old), params: { message: { title: "Changed" } }
    assert_response :forbidden
    post project_message_pin_path(project, old)
    assert_response :forbidden
    assert_equal "Old news", old.reload.title
  end

  test "the project home shows pinned and latest messages and the member's own drafts count" do
    get project_path(@alpha)
    assert_select "#project-messages ##{dom_id(messages(:rules))}"
    assert_select "#project-messages ##{dom_id(messages(:kickoff))}"
    assert_select "#project-messages", /1 draft only you can see/
    assert_select "#project-vault ##{dom_id(notes(:spec))}"
    assert_select "#project-vault", /1 draft only you can see/
  end
end
