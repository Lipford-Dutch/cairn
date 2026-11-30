# Notification email (M10), sent through the SMTP server in Cairn::Smtp. It is
# only ever called when email is on (Cairn::Smtp.configured?).
class NotificationMailer < ApplicationMailer
  # Several notifications that arrived close together, in one email.
  def batch(member, notifications)
    @member = member
    @notifications = notifications
    subject = notifications.one? ? "#{notifications.first.title}: #{notifications.first.body}" : "#{notifications.size} updates in Cairn"
    send_to member, subject.truncate(150)
  end

  # "Send a test" on the settings page.
  def test_message(member)
    @member = member
    send_to member, "Test email from Cairn"
  end

  private
    def send_to(member, subject)
      mail to: member.email_address, from: Cairn::Smtp.from, subject: subject,
        delivery_method: :smtp, delivery_method_options: Cairn::Smtp.settings
    end
end
