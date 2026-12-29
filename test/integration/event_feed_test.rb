require "test_helper"

# GET /api/events: what happened, pulled past a cursor.
class EventFeedTest < ActionDispatch::IntegrationTest
  setup do
    @token = agent_token_on(projects(:alpha))
    @card = cards(:frame_walls)
    @cursor = feed["next_cursor"]
  end

  test "it gives what is new past the cursor, oldest first, once" do
    @card.move_to(columns(:alpha_doing), position: 0, by: members(:person))
    @card.comment(by: members(:person), body: "<p>On it</p>")
    cards(:beta_card).comment(by: members(:other), body: "<p>Secret</p>")

    page = feed(after: @cursor)
    assert_equal %w[ moved commented ], page["data"].map { |event| event["action"] }
    assert_equal [ projects(:alpha).id ], page["data"].map { |event| event.dig("project", "id") }.uniq
    assert_empty feed(after: page["next_cursor"])["data"]
  end

  test "pages go on where the last ended, past what may not be seen" do
    5.times { cards(:beta_card).comment(by: members(:other), body: "<p>x</p>") }
    3.times { @card.comment(by: members(:person), body: "<p>x</p>") }
    seen, cursor = 0, @cursor
    4.times do
      page = feed(after: cursor, limit: 2)
      seen += page["data"].size
      cursor = page["next_cursor"]
    end
    assert_equal 3, seen
  end

  test "access is asked as it is read" do
    @card.comment(by: members(:person), body: "<p>x</p>")
    projects(:alpha).memberships.find_by!(member: members(:pats_agent)).destroy!
    assert_empty feed(after: @cursor)["data"]
    get "/api/events?project_id=#{projects(:alpha).id}", headers: bearer(@token)
    assert_response :not_found
  end

  test "a trashed item's earlier events are gone, and that it was trashed is told" do
    @card.comment(by: members(:person), body: "<p>x</p>")
    @card.trash!(by: members(:person))
    assert_equal %w[ trashed ], feed(after: @cursor)["data"].map { |event| event["action"] }
  end

  test "waiting ends when something happens, or at once when nobody can wait" do
    @card.comment(by: members(:person), body: "<p>x</p>")
    assert_equal 1, feed(after: @cursor, wait: 25)["data"].size

    Cairn::Work::Waiting.hold(pull: true) do |slot|
      assert slot
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      latest = feed["next_cursor"]
      page = feed(after: latest, wait: 25)
      assert_equal({ "data" => [], "next_cursor" => latest }, page)
      assert_equal "5", response.headers["Retry-After"]
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 5
    end
  end

  test "a wait with nothing to tell ends, and gives its slot back" do
    page = feed(after: @cursor, wait: 1)
    assert_empty page["data"]
    assert_nil response.headers["Retry-After"]
    Cairn::Work::Waiting.hold(pull: true) { |slot| assert slot }
  end

  test "a cursor past every event, as after a restore elsewhere, goes on from the last id given out" do
    page = feed(after: Event.last_id_given + 1000)
    assert_equal({ "data" => [], "next_cursor" => Event.last_id_given.to_s }, page)
    @card.comment(by: members(:person), body: "<p>x</p>")
    assert_equal %w[ commented ], feed(after: page["next_cursor"])["data"].map { |event| event["action"] }
  end

  test "a cursor must be a number" do
    get "/api/events?after=yesterday", headers: bearer(@token)
    assert_response :unprocessable_entity
  end

  private
    def feed(**query)
      get "/api/events", headers: bearer(@token), params: query
      assert_response :ok
      response.parsed_body
    end
end
