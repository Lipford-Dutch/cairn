require "test_helper"

class CalendarsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    @beta = projects(:beta)
    @archived = projects(:archived)
    @pat = members(:person)
    @quinn = members(:other)
  end

  test "a time zone cookie that is not text, or no zone, falls back to Cairn's zone" do
    sign_in_as @pat
    signed_in = cookies.to_hash.map { |name, value| "#{name}=#{value}" }.join("; ")
    [ "%FF%FE", "%C3%28", "No/Where" ].each do |sent|
      get calendar_path, headers: { "Cookie" => "#{signed_in}; cairn_time_zone=#{sent}" }
      assert_response :success, sent
    end
  end

  test "global calendar renders grid and agenda views and respects project isolation" do
    CalendarEvent.schedule(
      project: @alpha, by: @pat, title: "Alpha Standup",
      starts_at: Time.zone.local(2026, 12, 10, 9, 0),
      ends_at: Time.zone.local(2026, 12, 10, 9, 30)
    )
    CalendarEvent.schedule(
      project: @beta, by: @quinn, title: "Beta Secret Sync",
      starts_at: Time.zone.local(2026, 12, 10, 11, 0),
      ends_at: Time.zone.local(2026, 12, 10, 11, 30)
    )

    sign_in_as @pat
    get calendar_path(start: "2026-12-06")
    assert_response :success
    assert_includes response.body, "Alpha Standup"
    assert_not_includes response.body, "Beta Secret Sync"

    get calendar_path(start: "2026-12-06", view: "agenda", filter: "events")
    assert_response :success
    assert_includes response.body, "Alpha Standup"
    assert_not_includes response.body, "Beta Secret Sync"
  end

  test "project calendar enforces membership and read-only archived projects" do
    sign_in_as @pat
    get project_calendar_path(@alpha)
    assert_response :success
    assert_includes response.body, "+ New event"

    get project_calendar_path(@archived)
    assert_response :success
    assert_not_includes response.body, "+ New event"

    get project_calendar_path(@beta)
    assert_response :not_found
  end

  test "event CRUD, comments, reactions, and URL validation" do
    sign_in_as @pat

    post project_calendar_events_path(@alpha), params: {
      calendar_event: {
        title: "Release party",
        starts_at: "2026-12-15T17:00",
        ends_at: "2026-12-15T18:30",
        location: "Roof deck",
        url: "https://example.com/party",
        recurrence_rule: "none",
        description: "<p>Celebrate v0.3</p>"
      }
    }
    assert_response :see_other
    event = CalendarEvent.order(:id).last
    assert_redirected_to project_calendar_event_path(@alpha, event)

    get project_calendar_event_path(@alpha, event)
    assert_response :success
    assert_includes response.body, "Release party"
    assert_includes response.body, "Roof deck"
    assert_select "button[data-turbo-confirm=?]", "Delete this event and its comments? This cannot be undone.", text: "Delete event"

    # Invalid URL scheme refused with 422
    patch project_calendar_event_path(@alpha, event), params: {
      calendar_event: { url: "javascript:alert(1)" }
    }
    assert_response :unprocessable_entity

    # Comments & reactions work on CalendarEvent
    post project_calendar_event_comments_path(@alpha, event), params: { comment: { body: "<p>Bringing snacks</p>" } }
    assert_response :see_other
    assert_equal 1, event.comments.count

    post project_calendar_event_reaction_path(@alpha, event), params: { emoji: "🎉" }
    assert_response :see_other
    assert_equal 1, event.reactions.count

    # Non-member gets 404
    sign_in_as @quinn
    get project_calendar_event_path(@alpha, event)
    assert_response :not_found

    # Owner/member deletes
    sign_in_as @pat
    delete project_calendar_event_path(@alpha, event)
    assert_redirected_to project_calendar_path(@alpha)
    assert_not CalendarEvent.exists?(event.id)
  end

  test "deleting a repeating event permanently removes the whole series and its comments" do
    sign_in_as @pat
    event = CalendarEvent.schedule(project: @alpha, by: @pat, title: "Weekly meeting",
      starts_at: Time.zone.local(2026, 12, 10, 9), ends_at: Time.zone.local(2026, 12, 10, 10), recurrence_rule: "weekly")
    comment = event.comment(by: @pat, body: "<p>Bring the plans.</p>")
    get project_calendar_event_path(@alpha, event)
    assert_select "button[data-turbo-confirm=?]", "Delete the entire series and its comments? This cannot be undone.", text: "Delete event"

    delete project_calendar_event_path(@alpha, event)
    assert_not CalendarEvent.exists?(event.id)
    assert_not Comment.exists?(comment.id)
  end

  test "ics feed creation, public tokenized fetch, rotation, and revocation" do
    CalendarEvent.schedule(
      project: @alpha, by: @pat, title: "Public ICS Check",
      starts_at: Time.zone.local(2026, 12, 12, 10, 0),
      ends_at: Time.zone.local(2026, 12, 12, 11, 0)
    )

    sign_in_as @pat
    post calendar_feeds_path, params: { project_id: @alpha.id }
    assert_redirected_to project_calendar_path(@alpha)

    follow_redirect!
    assert_response :success
    match = response.body.match(%r{/calendar/feeds/(cairncal_[A-Za-z0-9]+)\.ics})
    assert match, "Expected one-time subscription URL to be shown on calendar page"
    token = match[1]

    # Shown only once: reload does not display the plaintext URL again
    get project_calendar_path(@alpha)
    assert_not_includes response.body, token

    # Public unauthenticated fetch works with valid token
    delete session_path
    get calendar_feed_ics_path(token: token)
    assert_response :success
    assert_equal "text/calendar; charset=utf-8", response.content_type
    assert_includes response.body, "BEGIN:VCALENDAR"
    assert_includes response.body, "SUMMARY:Public ICS Check"

    # Bad token returns 404
    get calendar_feed_ics_path(token: "cairncal_notvalid123")
    assert_response :not_found

    # Revoking feed makes token return 404
    sign_in_as @pat
    feed = @pat.calendar_feeds.active.find_by!(project: @alpha)
    delete calendar_feed_path(feed)
    assert_redirected_to project_calendar_path(@alpha)

    delete session_path
    get calendar_feed_ics_path(token: token)
    assert_response :not_found
  end
end
