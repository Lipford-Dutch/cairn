# One thing a member is told (M10), made by Notifier. It goes out by push to
# each of the member's devices straight away, and by email in a batch: the
# first notification waiting for email starts a short wait, and everything
# that arrives for that member meanwhile goes in the same email. Each push and
# each email asks again, just before it goes, whether the member may still
# see the subject (#deliverable?), so someone taken off the project since
# the event, or an item turned private, tells them nothing.
#
# Every notification also lands in the member's in-app inbox (v0.2), whatever
# their push and email choices, and stays unread until they open it or mark
# it read. The inbox and its unread count show only what Access still lets
# them see (#visible_to?), and the count in the header is broadcast to the
# member's own stream ([member, :notifications]) whenever it changes.
class Notification < ApplicationRecord
  KINDS = %w[ assigned mentioned posted commented work check_in ].freeze
  EMAIL_WAIT = 2.minutes
  # Waiting longer than this, the batch and its retries are over or lost.
  EMAIL_STALE = 15.minutes
  # Not sent in this long, it is not emailed at all: it is old news, and is
  # in the inbox. It also ends the tries at an address that never works.
  EMAIL_GIVE_UP = 1.day

  belongs_to :member
  belongs_to :actor, class_name: "Member", optional: true
  # What it is about: the item, or the comment on it. Nil once deleted.
  belongs_to :subject, polymorphic: true, optional: true

  validates :kind, inclusion: { in: KINDS }

  # The most unread notifications counted for the badge; more shows as "99+".
  COUNT_LIMIT = 100

  scope :email_pending, -> { where(email_pending: true) }
  scope :unread, -> { where(read_at: nil) }
  scope :recent, -> { order(id: :desc) }

  after_create_commit { Notification.broadcast_unread_count(member) }

  # Writes a Notifier::Notice to the member's inbox and sends it the ways they
  # chose for its kind. Returns the notification.
  def self.deliver(notice, actor: nil)
    member = notice.member
    preference = member.notification_preference(notice.kind)
    push = preference.push && member.push_subscriptions.exists?
    email = preference.email && member.email_address.present? && Cairn::Smtp.configured?

    notification = create!(member: member, actor: actor, kind: notice.kind, subject: notice.subject, title: notice.title,
      body: notice.body, path: notice.path, email_pending: email)
    notification.push_to_devices if push
    notification.email_later if email
    notification
  end

  # Sends the member's waiting notifications in one email, then marks them
  # sent; any the member may no longer see are dropped unsent. Run by
  # EmailBatchJob.
  def self.send_pending_email(member)
    pending, gone = member.notifications.email_pending.order(:id).to_a.partition(&:deliverable?)
    where(id: gone.map(&:id)).update_all(email_pending: false) if gone.any?
    return if pending.empty? || !Cairn::Smtp.configured?

    NotificationMailer.batch(member, pending).deliver_now
    where(id: pending.map(&:id)).update_all(email_pending: false, emailed_at: Time.current)
  end

  # Starts a batch again for each member whose email was left waiting. Run by
  # SweepPendingEmailsJob.
  def self.sweep_pending_email
    return unless Cairn::Smtp.configured?

    given_up = email_pending.where(created_at: ...EMAIL_GIVE_UP.ago).update_all(email_pending: false)
    Rails.logger.warn("Gave up emailing #{given_up} notifications older than a day; they are in the inbox") if given_up.positive?

    Member.where(id: email_pending.where(created_at: ...EMAIL_STALE.ago).select(:member_id)).find_each do |member|
      EmailBatchJob.perform_later(member)
    end
  end

  # "Send a test" on the settings page: a push to each device and an email,
  # whatever the preferences say. Returns what was sent.
  def self.send_test(member)
    devices = member.push_subscriptions.to_a
    payload = { title: "Cairn", body: "Test notification. Push works on this device.", path: "/settings/notifications", tag: "cairn-test" }.to_json
    devices.each { |subscription| PushJob.perform_later(subscription, payload) }
    email = Cairn::Smtp.configured? && member.email_address.present?
    NotificationMailer.test_message(member).deliver_later if email
    { devices: devices.size, email: email }
  end

  # Marks every unread notification of the member's read.
  def self.mark_all_read!(member)
    member.notifications.unread.update_all(read_at: Time.current)
    broadcast_unread_count(member)
  end

  # Marks every unread notification of the member's about item read in one query.
  def self.mark_read_for!(member, item)
    return 0 unless member && item

    updated = member.notifications.unread.merge(for_item(item)).update_all(read_at: Time.current)
    broadcast_unread_count(member) if updated.positive?
    updated
  end

  def self.for_item(item)
    scope = where(subject_type: item.class.name, subject_id: item.id)
    if item.respond_to?(:comments)
      scope = scope.or(where(subject_type: "Comment", subject_id: Comment.where(commentable: item).select(:id)))
    end
    if item.is_a?(Card)
      scope = scope.or(where(subject_type: "Step", subject_id: Step.where(card_id: item.id).select(:id)))
    elsif item.is_a?(CheckIn)
      answer_ids = CheckInAnswer.where(check_in_id: item.id).select(:id)
      scope = scope.or(where(subject_type: "CheckInAnswer", subject_id: answer_ids))
        .or(where(subject_type: "Comment", subject_id: Comment.where(commentable_type: "CheckInAnswer", commentable_id: answer_ids).select(:id)))
    end
    scope
  end

  def self.preload_subjects(notifications)
    subjects = notifications.map(&:subject).compact
    return notifications if subjects.empty?

    ItemProjects.preload(subjects)
    check_ins = subjects.grep(CheckIn)
    ActiveRecord::Associations::Preloader.new(records: check_ins, associations: :project).call if check_ins.any?
    notifications
  end

  # How many unread notifications the member may still see, up to COUNT_LIMIT.
  def self.unread_count(member, access: nil)
    return 0 unless member

    access ||= Access.new(member)
    list = member.notifications.unread.recent.limit(COUNT_LIMIT).includes(:subject).to_a
    preload_subjects(list)
    list.count { |notification| notification.visible_to?(access) }
  end

  def self.stream(member)
    [ member, :notifications ]
  end

  # Replaces every unread badge on the member's open pages.
  def self.broadcast_unread_count(member)
    Turbo::StreamsChannel.broadcast_replace_to(*stream(member), targets: ".inbox-count",
      partial: "inbox/count", locals: { count: unread_count(member) })
  end

  def read?
    read_at.present?
  end

  def mark_read!
    return if read?

    update!(read_at: Time.current)
    Notification.broadcast_unread_count(member)
  end

  # The top-level item a notification opens (a card for a step or comment,
  # a check-in for an answer or its comment, otherwise the subject itself).
  def item
    case subject
    when Comment
      subject.commentable.is_a?(CheckInAnswer) ? subject.commentable.check_in : subject.commentable
    when Step then subject.card
    when CheckInAnswer then subject.check_in
    else subject
    end
  end

  def project
    item&.project
  end

  def subject_trashed?
    return true if subject.try(:trashed?)

    item.try(:trashed?) || false
  end

  # Is the subject still there, not in the trash, and seen by the member?
  def visible_to?(access)
    subject.present? && !subject_trashed? && access.see?(subject)
  end

  # From an agent, or about work an agent did.
  def from_agent?
    kind == "work" || actor&.agent?
  end

  # A path inside Cairn, never one to another site.
  def safe_path
    path.to_s.start_with?("/") && !path.to_s.start_with?("//") ? path : "/"
  end

  # What a device receives: read by app/views/pwa/service-worker.js.
  def push_payload
    { title: title, body: body, path: path, tag: path }.to_json
  end

  def push_to_devices
    member.push_subscriptions.each { |subscription| PushJob.perform_later(subscription, push_payload, self) }
  end

  # May the member still be told? Asked right before every send.
  def deliverable?
    member.person? && member.active? && subject.present? && !subject_trashed? && Access.new(member).see?(subject)
  end

  # The first notification waiting for email starts the batch; later ones
  # join it.
  def email_later
    return if member.notifications.email_pending.where.not(id: id).exists?

    EmailBatchJob.set(wait: EMAIL_WAIT).perform_later(member)
  end

  def url
    URI.join(Cairn::Smtp.app_url, path).to_s
  end
end
