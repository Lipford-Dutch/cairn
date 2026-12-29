require "test_helper"

class CollaborationControllersTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @other = members(:other)
    @alpha = projects(:alpha)
    @beta = projects(:beta)
    @card = cards(:frame_walls)
    @message = messages(:kickoff)
    @note = notes(:spec)
    sign_in_as @pat
  end

  test "voting and casting ballots via Turbo Stream on cards and messages" do
    post project_card_vote_path(@alpha, @card), params: { vote: { quorum: 2 } }, as: :turbo_stream
    assert_response :success
    assert_match "0 of 2 approved", response.body

    post project_card_vote_ballot_path(@alpha, @card), params: { ballot: { choice: "approve", note: "Ready" } }, as: :turbo_stream
    assert_response :success
    assert_match "1 of 2 approved", response.body
    assert_match "Ready", response.body

    patch project_card_vote_path(@alpha, @card), as: :turbo_stream
    assert_response :success
    assert_match "Closed", response.body

    patch project_card_vote_path(@alpha, @card), params: { reopen: "1" }, as: :turbo_stream
    assert_response :success
    assert_match "1 of 2 approved", response.body

    # Archived project returns 403
    post project_card_vote_path(projects(:archived), cards(:archived_card)), params: { vote: { quorum: 1 } }
    assert_response :forbidden
  end

  test "reactions toggle and delete via Turbo Stream across cards, messages, notes, and comments" do
    comment = @message.comment(by: @pat, body: "<p>Boost me</p>")

    [
      project_card_reaction_path(@alpha, @card),
      project_message_reaction_path(@alpha, @message),
      project_note_reaction_path(@alpha, @note),
      project_comment_reaction_path(@alpha, comment)
    ].each do |path|
      post path, params: { emoji: "🚀" }, as: :turbo_stream
      assert_response :success
      assert_match "🚀", response.body

      delete path, params: { emoji: "🚀" }, as: :turbo_stream
      assert_response :success
    end

    post project_card_reaction_path(@alpha, @card), params: { emoji: "invalid" }, as: :turbo_stream
    assert_response :unprocessable_entity

    # Comment on someone else's draft returns 404
    draft_comment = messages(:pats_draft).comment(by: @pat, body: "<p>Private</p>")
    sign_in_as @sam
    post project_comment_reaction_path(@alpha, draft_comment), params: { emoji: "👍" }
    assert_response :not_found
  end

  test "create and delete project labels and attach and detach them within the project" do
    post project_labels_path(@alpha), params: { label: { name: "Launch", color: "pine" } }
    assert_redirected_to project_labels_path(@alpha)
    label = @alpha.labels.find_by!(name: "Launch")

    post project_card_labels_path(@alpha, @card), params: { label_id: label.id }, as: :turbo_stream
    assert_response :success
    assert_match "Launch", response.body
    assert_includes @card.reload.labels, label

    delete project_card_label_path(@alpha, @card, label), as: :turbo_stream
    assert_response :success
    assert_not_includes @card.reload.labels, label

    # Cross-project label cannot be attached (404)
    beta_label = Label.create_for(project: @beta, by: members(:owner), name: "Secret", color: "plum")
    post project_card_labels_path(@alpha, @card), params: { label_id: beta_label.id }
    assert_response :not_found

    delete project_label_path(@alpha, beta_label)
    assert_response :not_found
    assert Label.exists?(beta_label.id)

    delete project_label_path(@alpha, label)
    assert_redirected_to project_labels_path(@alpha)
    assert_not Label.exists?(label.id)
  end

  test "message categories filter and notify specific people picker" do
    post project_messages_path(@alpha), params: {
      message: { title: "Q2 Pitch", body: "<p>Let us build</p>", category: "pitch" },
      notify_selection_present: "1",
      notify_member_ids: [ @sam.id ]
    }
    assert_response :redirect
    follow_redirect!
    assert_select ".byline__notified", text: /Notified 1 person/
    assert_select ".writing__pinned", text: /Pitch/

    # Quiet publish
    post project_messages_path(@alpha), params: {
      message: { title: "Quiet FYI", body: "<p>No ping</p>", category: "fyi" },
      notify_selection_present: "1"
    }
    assert_response :redirect
    follow_redirect!
    assert_select ".byline__notified", 0

    # Category filter
    get project_messages_path(@alpha, category: "pitch")
    assert_response :success
    assert_select "#messages a", text: "Q2 Pitch"
    assert_select "#messages a", text: "Quiet FYI", count: 0
  end

  test "subscriptions toggle via PUT Turbo Stream and enforces project and draft isolation" do
    put project_subscriptions_path(@alpha),
      params: { subscribable_type: "Card", subscribable_id: @card.id, subscribed: "false" },
      as: :turbo_stream
    assert_response :success
    assert_match "Muted", response.body
    assert_not @card.reload.subscribed_by?(@pat)

    put project_subscriptions_path(@alpha),
      params: { subscribable_type: "Card", subscribable_id: @card.id, subscribed: "true" },
      as: :turbo_stream
    assert_response :success
    assert_match "Subscribed", response.body
    assert @card.reload.subscribed_by?(@pat)

    # Another member cannot subscribe to Pat's draft
    sign_in_as @sam
    put project_subscriptions_path(@alpha),
      params: { subscribable_type: "Message", subscribable_id: messages(:pats_draft).id }
    assert_response :not_found

    # Non-project member gets 404
    sign_in_as @other
    put project_subscriptions_path(@alpha),
      params: { subscribable_type: "Card", subscribable_id: @card.id }
    assert_response :not_found
  end
end
