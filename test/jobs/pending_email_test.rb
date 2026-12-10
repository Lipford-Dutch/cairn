require "test_helper"
require "fugit"

# Waiting notification email survives a mail server that is down for a while,
# and a batch job that was lost.
class PendingEmailTest < ActiveSupport::TestCase
  setup do
    @sam = members(:teammate)
    @smtp = FakeSmtpServer.start
  end

  teardown { @smtp.stop }

  def waiting(member: @sam, age: 1.hour, title: "Frame the walls")
    Notification.create!(member: member, kind: "assigned", subject: cards(:frame_walls), title: title,
      body: "assigned to you", path: "/", email_pending: true, created_at: age.ago)
  end

  def failing_with(error)
    NotificationMailer.define_singleton_method(:batch) { |*| raise error }
    yield
  ensure
    NotificationMailer.singleton_class.remove_method(:batch)
  end

  def with_mail(&block)
    with_env(@smtp.env, &block)
  end

  [ Net::SMTPServerBusy.new("421 busy"), Net::OpenTimeout.new, Net::ReadTimeout.new, SocketError.new,
    Errno::ECONNREFUSED.new, Errno::ECONNRESET.new, EOFError.new ].each do |error|
    test "#{error.class} is tried again and the mail stays waiting" do
      notification = waiting
      with_mail do
        failing_with(error) { EmailBatchJob.perform_now(@sam) }
        assert_enqueued_with(job: EmailBatchJob, args: [ @sam ])
        assert notification.reload.email_pending

        perform_enqueued_jobs(only: EmailBatchJob)
      end
      assert_equal 1, @smtp.messages.size
      assert_not notification.reload.email_pending
    end
  end

  test "a server that stays down ends in a log line, not a raise, and the sweeper starts again" do
    notification = waiting
    with_mail do
      failing_with(Errno::ECONNREFUSED.new) do
        assert_nothing_raised { perform_enqueued_jobs { EmailBatchJob.perform_later(@sam) } }
      end
      assert notification.reload.email_pending

      perform_enqueued_jobs { SweepPendingEmailsJob.perform_later }
    end
    assert_equal [ [ "sam@example.com" ] ], @smtp.messages.map(&:to)
    assert_not notification.reload.email_pending
  end

  test "the sweeper queues one batch per member with stale mail, and leaves fresh mail to its own batch" do
    2.times { waiting }
    waiting(member: members(:person), age: 1.minute)
    with_mail { SweepPendingEmailsJob.perform_now }
    assert_equal [ @sam.to_gid.to_s ], enqueued_jobs.select { |job| job["job_class"] == "EmailBatchJob" }
      .map { |job| job["arguments"].first["_aj_globalid"] }
  end

  test "several batches for the same mail send it once" do
    waiting
    with_mail do
      3.times { SweepPendingEmailsJob.perform_now }
      EmailBatchJob.perform_later(@sam)
      perform_enqueued_jobs(only: EmailBatchJob)
    end
    assert_equal 1, @smtp.messages.size
  end

  test "one member's batches never run side by side" do
    assert_equal 1, EmailBatchJob.concurrency_limit
    assert_equal EmailBatchJob.new(@sam).concurrency_key, EmailBatchJob.new(@sam).concurrency_key
    assert_not_equal EmailBatchJob.new(@sam).concurrency_key, EmailBatchJob.new(members(:person)).concurrency_key
  end

  test "mail that could not be sent for a day is given up on and stays in the inbox" do
    old = waiting(age: 25.hours)
    with_mail { perform_enqueued_jobs { SweepPendingEmailsJob.perform_later } }
    assert_empty @smtp.messages
    assert_not old.reload.email_pending
    assert_nil old.emailed_at
    assert_not old.read?
  end

  test "with email off the sweeper does nothing" do
    notification = waiting
    with_env("CAIRN_SMTP_HOST" => nil) { assert_no_enqueued_jobs { SweepPendingEmailsJob.perform_now } }
    assert notification.reload.email_pending
  end

  test "the sweeper is scheduled" do
    tasks = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production")
    task = tasks.values.find { |entry| entry["class"] == "SweepPendingEmailsJob" }
    assert task, "in config/recurring.yml"
    assert Fugit.parse(task["schedule"])
  end
end
