require "test_helper"

# Completing a to-do and publishing a draft from several processes at once,
# on separate connections to the one database file (as Puma workers, or the
# API beside the web UI, would): each happens, and is recorded, once.
class TransitionConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  WORKERS = 4

  # A to-do and a draft of this test's own, at the end of the list.
  setup do
    @pat = members(:person)
    @last_event = Event.maximum(:id).to_i
    @todo = todo_lists(:punch).add_todo(by: @pat, title: "Paint once")
    @draft = Message.write(project: projects(:alpha), by: @pat, title: "Publish once", body: "<p>Once</p>", draft: true)
  end

  # Nothing here is rolled back: remove what this test made.
  teardown do
    Event.where("id > ?", @last_event).delete_all
    [ @todo, @draft ].each { |record| SearchEntry.remove(record) }
    ActionText::RichText.where(record: [ @todo, @draft ]).delete_all
    Todo.where(id: @todo.id).delete_all
    Message.where(id: @draft.id).delete_all
  end

  test "a to-do completed by several at once is completed and recorded once" do
    at_once { Todo.find(@todo.id).complete!(by: Member.find(@pat.id)) }
    assert @todo.reload.completed?
    assert_equal [ "completed" ], events_for(@todo)
  end

  test "a draft published by several at once is published and recorded once" do
    at_once { Message.find(@draft.id).revise(by: Member.find(@pat.id), publish: true) }
    assert_not @draft.reload.draft?
    assert_equal [ "published" ], events_for(@draft)
  end

  test "a stale copy completing or publishing again records nothing more" do
    stale_todo, stale_draft = Todo.find(@todo.id), Message.find(@draft.id)
    Todo.find(@todo.id).complete!(by: @pat)
    Message.find(@draft.id).revise(by: @pat, publish: true)

    stale_todo.complete!(by: @pat)
    stale_draft.revise(by: @pat, publish: true)
    assert_equal [ "completed" ], events_for(@todo)
    assert_equal [ "published" ], events_for(@draft)
  end

  private
    def at_once(&work)
      ActiveRecord::Base.connection_pool.disconnect!
      start = Process.clock_gettime(Process::CLOCK_REALTIME) + 1
      pids = WORKERS.times.map do
        fork do
          ActiveRecord::Base.establish_connection
          ActiveRecord::Base.connection.execute("SELECT 1")
          sleep [ start - Process.clock_gettime(Process::CLOCK_REALTIME), 0 ].max
          work.call
          exit!(0)
        rescue Exception => error # rubocop:disable Lint/RescueException
          warn "worker: #{error.class}: #{error.message}"
          exit!(1)
        end
      end
      pids.each { |pid| Process.wait(pid); assert $?.success? }
      ActiveRecord::Base.establish_connection
    end

    def events_for(record)
      Event.where(eventable: record, action: %w[ completed published ]).order(:id).pluck(:action)
    end
end
