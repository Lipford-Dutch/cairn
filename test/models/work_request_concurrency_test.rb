require "test_helper"

# Connectors asking at once, from separate processes on the one database
# file (as Puma workers would serve them): every request is handed out
# exactly once.
class WorkRequestConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  WORKERS = 4
  REQUESTS = 30

  # Each request is for its own card: an agent works on an item once at a time.
  setup do
    @pat, @agent = members(:person), members(:pats_agent)
    projects(:alpha).memberships.find_or_create_by!(member: @agent)
    column = cards(:frame_walls).column
    @cards = REQUESTS.times.map { |i| column.add_card(by: @pat, title: "Job #{i}") }
    @ids = @cards.map { |card| WorkRequest.ask(agent: @agent, item: card, by: @pat).id }
  end

  # Nothing here is rolled back: remove the requests, the cards and what they left.
  teardown do
    cards = Card.where(id: @cards.map(&:id)).to_a
    requests = WorkRequest.where(id: @ids).or(WorkRequest.where(item: cards))
    Event.where(work_request_id: requests.select(:id)).or(Event.where(eventable: cards)).delete_all
    requests.delete_all
    cards.each { |card| SearchEntry.remove(card) }
    CardAssignment.where(card: cards).delete_all
    Card.where(id: cards.map(&:id)).delete_all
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

  test "starting an agent from several processes at once queues one request; the rest are conflicts" do
    card = @cards.first
    card.revise(by: @pat, assignee_ids: [ @agent.id ])
    WorkRequest.where(item: card, agent: @agent).unfinished.update_all(status: "cancelled")
    ActiveRecord::Base.connection_pool.disconnect!
    readers = WORKERS.times.map do
      reader, writer = IO.pipe
      fork do
        reader.close
        ActiveRecord::Base.establish_connection
        outcome = begin
          Card.find(card.id).start_agent!(Member.find(@agent.id), by: Member.find(@pat.id)) && "queued"
        rescue WorkRequest::Conflict
          "conflict"
        end
        writer.puts outcome
        exit!(0)
      rescue Exception => error # rubocop:disable Lint/RescueException
        warn "worker: #{error.class}: #{error.message}"
        exit!(1)
      end
      writer.close
      reader
    end
    outcomes = readers.map { |reader| reader.read.strip.tap { reader.close } }
    Process.waitall.each { |_pid, status| assert status.success? }
    ActiveRecord::Base.establish_connection

    assert_equal 1, WorkRequest.where(item: card, agent: @agent).unfinished.count
    assert_equal [ "conflict" ] * (WORKERS - 1) + [ "queued" ], outcomes.sort
  end
end
