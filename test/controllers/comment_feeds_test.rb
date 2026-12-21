require "test_helper"

# Comments and @mentions on every kind of item people discuss show in the
# feeds: the project's home and activity, everyone's activity, and mentions.
class CommentFeedsTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    @pat = members(:person)
    @sam = members(:teammate)
  end

  def assert_feeds_show(commentable, title)
    comment = nil
    perform_enqueued_jobs do
      comment = commentable.comment(by: @sam, body: "<p>Thoughts #{mention(@pat)}</p>")
    end
    assert comment.persisted?, comment.errors.full_messages.to_sentence
    sign_in_as @pat
    [ project_path(@alpha), project_activity_path(@alpha), activity_path ].each do |path|
      get path
      assert_response :success, "#{commentable.class.name} on #{path}"
    end
    get mentions_path
    assert_redirected_to inbox_path(filter: "mentions")
    follow_redirect!
    assert_response :success
    assert_select ".inbox-item", text: /#{Regexp.escape(title)}/
    get activity_path
    assert_select ".event", text: /Sam Teammate commented on #{Regexp.escape(title)}/
  end

  test "a calendar event" do
    event = CalendarEvent.schedule(project: @alpha, by: @pat, title: "Site walk", starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour)
    assert event.persisted?
    assert_feeds_show event, "Site walk"
  end

  test "a mention in a calendar event's own description" do
    perform_enqueued_jobs do
      CalendarEvent.schedule(project: @alpha, by: @sam, title: "Site walk", description: "<p>#{mention(@pat)}</p>",
        starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour)
    end
    sign_in_as @pat
    get mentions_path
    assert_redirected_to inbox_path(filter: "mentions")
    follow_redirect!
    assert_response :success
    assert_select ".inbox-item", text: /Site walk/
  end

  test "a check-in answer" do
    check_in = check_ins(:weekly_alpha)
    answer = check_in.answers.create!(member: @pat, asked_on: Date.current, body: "<p>Framing</p>", edited_by: @pat)
    assert_feeds_show answer, check_in.question
  end

  test "every other kind" do
    assert_feeds_show cards(:frame_walls), "Frame the walls"
    assert_feeds_show todos(:nails), "Buy nails"
    assert_feeds_show messages(:kickoff), "Kickoff"
    assert_feeds_show notes(:spec), "Spec"
  end
end
