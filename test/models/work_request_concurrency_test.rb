require "test_helper"

# Connectors asking at once, from separate processes on the one database
# file (as Puma workers would serve them): every request is handed out
# exactly once.
class WorkRequestConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  WORKERS = 4
  REQUESTS = 30

  setup do
    @pat, @agent = members(:person), members(:pats_agent)
    projects(:alpha).memberships.find_or_create_by!(member: @agent)
    @ids = REQUESTS.times.map { WorkRequest.ask(agent: @agent, item: cards(:frame_walls), by: @pat).id }
  end

  teardown do
    Event.where(work_request_id: @ids).delete_all
    WorkRequest.where(id: @ids).delete_all
    Membership.where(member: @agent).delete_all
  end

  test "two connectors asking at once never get the same request" do
    ActiveRecord::Base.connection_pool.disconnect!
    readers = WORKERS.times.map do
      reader, writer = IO.pipe
      fork do
        reader.close
        ActiveRecord::Base.establish_connection
        taken = []
        while (request = WorkRequest.hand_out([ @agent.id ]))
          taken << request.id
        end
        writer.puts taken.join(",")
        writer.close
        exit!(0)
      rescue Exception => error # rubocop:disable Lint/RescueException
        warn "worker: #{error.class}: #{error.message}"
        exit!(1)
      end
      writer.close
      reader
    end
    taken = readers.flat_map { |reader| reader.read.strip.split(",").map(&:to_i).tap { reader.close } }
    Process.waitall.each { |_pid, status| assert status.success? }
    ActiveRecord::Base.establish_connection

    assert_equal @ids.sort, taken.sort, "each request handed out once"
    assert WorkRequest.where(id: @ids).all? { |request| request.handouts == 1 }
  end
end
