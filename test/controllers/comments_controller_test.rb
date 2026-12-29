require "test_helper"

class CommentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    sign_in_as members(:person)
  end

  test "comment on each kind of item and land back on it" do
    { project_card_comments_path(@alpha, cards(:frame_walls)) => cards(:frame_walls),
      project_todo_comments_path(@alpha, todos(:nails)) => todos(:nails),
      project_message_comments_path(@alpha, messages(:kickoff)) => messages(:kickoff),
      project_note_comments_path(@alpha, notes(:spec)) => notes(:spec) }.each do |path, item|
      post path, params: { comment: { body: "<p>On #{item.class}</p>" } }
      comment = item.comments.last
      assert_redirected_to polymorphic_path([ @alpha, item ], anchor: "comment_#{comment.id}")
      follow_redirect!
      assert_select "##{dom_id(comment)} .comment__body", text: "On #{item.class}"
    end
  end

  test "edit a comment with a mention missing its content type" do
    sgid = members(:teammate).attachable_sgid
    body = %(<action-text-attachment sgid="#{sgid}"></action-text-attachment>)
    post project_card_comments_path(@alpha, cards(:frame_walls)), params: { comment: { body: body } }

    get edit_project_comment_path(@alpha, cards(:frame_walls).comments.last)
    assert_response :success
    assert_includes css_select("lexxy-editor").first["value"], 'content-type="application/vnd.cairn.mention"'
  end

  test "edit and delete your own comment" do
    comment = cards(:frame_walls).comment(by: members(:person), body: "<p>Old</p>")
    get edit_project_comment_path(@alpha, comment)
    assert_response :success
    patch project_comment_path(@alpha, comment), params: { comment: { body: "<p>New</p>" } }
    assert_redirected_to project_card_path(@alpha, cards(:frame_walls), anchor: "comment_#{comment.id}")
    follow_redirect!
    assert_select "##{dom_id(comment)}", text: /New.*/m
    assert_select "##{dom_id(comment)} .muted", text: "· edited"

    delete project_comment_path(@alpha, comment)
    assert_redirected_to project_card_path(@alpha, cards(:frame_walls))
    assert_not Comment.exists?(comment.id)
  end

  test "someone else's comment cannot be edited or deleted, and shows no buttons" do
    comment = cards(:frame_walls).comment(by: members(:teammate), body: "<p>Sam's</p>")
    get project_card_path(@alpha, cards(:frame_walls))
    assert_select "##{dom_id(comment)} a", text: "Edit", count: 0
    get edit_project_comment_path(@alpha, comment)
    assert_response :forbidden
    patch project_comment_path(@alpha, comment), params: { comment: { body: "<p>Taken</p>" } }
    assert_response :forbidden
    delete project_comment_path(@alpha, comment)
    assert_response :forbidden
    assert_includes comment.reload.body.to_plain_text, "Sam's"
  end

  test "a comment is found only through its own project" do
    comment = cards(:frame_walls).comment(by: members(:person), body: "<p>Mine</p>")
    other = Project.start(by: members(:person), name: "Elsewhere")
    get edit_project_comment_path(other, comment)
    assert_response :not_found
  end

  test "a comment on a draft is not found by anyone but the draft's author" do
    comment = messages(:pats_draft).comment(by: members(:person), body: "<p>Draft talk</p>")
    [ members(:teammate), members(:owner) ].each do |member|
      sign_in_as member
      get edit_project_comment_path(@alpha, comment)
      assert_response :not_found
      patch project_comment_path(@alpha, comment), params: { comment: { body: "<p>Taken</p>" } }
      assert_response :not_found
      delete project_comment_path(@alpha, comment)
      assert_response :not_found
      post project_message_comments_path(@alpha, messages(:pats_draft)), params: { comment: { body: "<p>Hi</p>" } }
      assert_response :not_found
    end
    assert_equal [ comment ], messages(:pats_draft).comments.to_a
  end

  test "an item in another project takes no comment" do
    post project_card_comments_path(@alpha, cards(:beta_card)), params: { comment: { body: "<p>Hi</p>" } }
    assert_response :not_found
    assert_empty cards(:beta_card).comments
  end

  test "an empty comment comes back with a message" do
    post project_card_comments_path(@alpha, cards(:frame_walls)), params: { comment: { body: "" } }
    follow_redirect!
    assert_select ".flash--alert", /can't be blank/
  end

  test "posting a comment to a trashed item returns 404 and saves nothing" do
    card = cards(:frame_walls)
    card.trash!(by: members(:person))
    post project_card_comments_path(@alpha, card), params: { comment: { body: "<p>Nope</p>" } }
    assert_response :not_found
    assert_empty card.comments
  end
end
