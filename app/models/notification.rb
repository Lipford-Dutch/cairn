# One thing a member is told (M10), made by Notifier. It goes out by push to
# each of the member's devices straight away, and by email in a batch: the
# first notification waiting for email starts a short wait, and everything
# that arrives for that member meanwhile goes in the same email. Each push and
# each email asks again, just before it goes, whether the member may still
# see the subject (#deliverable?), so someone taken off the project since
# the event, or an item turned private, tells them nothing.
class Notification < ApplicationRecord
  KINDS = %w[ assigned mentioned commented work ].freeze
  EMAIL_WAIT = 2.minutes

  belongs_to :member
  belongs_to :actor, class_name: "Member", optional: true
  # What it is about: the item, or the comment on it. Nil once deleted.
  belongs_to :subject, polymorphic: true, optional: true

  validates :kind, inclusion: { in: KINDS }

  scope :email_pending, -> { where(email_pending: true) }

  # Sends a Notifier::Notice the ways its member chose for its kind. Returns
  # the notification, or nil when the member hears about this kind nowhere.
  def self.deliver(notice, actor: nil)
    member = notice.member
    preference = member.notification_preference(notice.kind)
    push = preference.push && member.push_subscriptions.exists?
    email = preference.email && member.email_address.present? && Cairn::Smtp.configured?
    return unless push || email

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

  # What a device receives: read by app/views/pwa/service-worker.js.
  def push_payload
    { title: title, body: body, path: path, tag: path }.to_json
  end

  def push_to_devices
    member.push_subscriptions.each { |subscription| PushJob.perform_later(subscription, push_payload, self) }
  end

  # May the member still be told? Asked right before every send.
  def deliverable?
    member.person? && member.active? && subject.present? && Access.new(member).see?(subject)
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
