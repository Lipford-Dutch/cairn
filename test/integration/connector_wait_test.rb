require "test_helper"

# The connector's long wait over real HTTP requests, with the query cache on
# as in production, while another process changes the database: work queued
# there is handed out within about a second, and a token revoked there ends
# the wait. Nothing is rolled back, so every row made here is removed after.
class ConnectorWaitTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  setup do
    @pat, @agent, @card = members(:person), members(:pats_agent), cards(:frame_walls)
    projects(:alpha).memberships.find_or_create_by!(member: @agent)
    @last_ids = { WorkRequest => WorkRequest.maximum(:id).to_i, Event => Event.maximum(:id).to_i,
      Notification => Notification.maximum(:id).to_i, ConnectorToken => ConnectorToken.maximum(:id).to_i }
    @token = connector_token_for(@pat)
  end

  teardown do
    Process.waitall
    # Children first: notifications point at events, events at requests.
    [ Notification, Event, WorkRequest, ConnectorToken ].each { |model| model.where("id > ?", @last_ids[model]).delete_all }
    Membership.where(member: @agent).delete_all
  end

  test "work queued by another process during a wait is handed out within about a second" do
    in_another_process(after: 1.5) do
      WorkRequest.ask(agent: Member.find(@agent.id), item: Card.find(@card.id), by: Member.find(@pat.id))
    end

    elapsed = timed { get "/api/connector/work", params: { wait: 8 }, headers: bearer(@token) }
    assert_response :ok
    assert_equal "Frame the walls", response.parsed_body.dig("source", "title")
    assert_operator elapsed, :<, 4, "handed out at the next pass, not at the end of the wait"
  end

  test "a token revoked by another process during a wait ends it, and gets nothing" do
    in_another_process(after: 1.5) do
      ConnectorToken.where(member_id: @pat.id).update_all(revoked_at: Time.current)
      WorkRequest.ask(agent: Member.find(@agent.id), item: Card.find(@card.id), by: Member.find(@pat.id))
    end

    elapsed = timed { get "/api/connector/work", params: { wait: 8 }, headers: bearer(@token) }
    assert_response :unauthorized
    assert_operator elapsed, :<, 4
    assert WorkRequest.where("id > ?", @last_ids[WorkRequest]).none?(&:handed_out?), "the work stays queued"
  end

  private
    # Runs the block in a forked process after a pause, on its own database
    # connection, as another Puma worker or bin/cairn would.
    def in_another_process(after:)
      fork do
        sleep after
        ActiveRecord::Base.establish_connection
        yield
        exit!(0)
      rescue Exception => error # rubocop:disable Lint/RescueException
        warn "other process: #{error.class}: #{error.message}"
        exit!(1)
      end
    end

    def timed
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      yield
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    end
end
