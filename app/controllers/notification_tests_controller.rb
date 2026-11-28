# "Send a test": a push to each of your devices and an email, when email is on.
class NotificationTestsController < ApplicationController
  def create
    sent = Notification.send_test(Current.member)
    parts = []
    parts << "a push to #{helpers.pluralize(sent[:devices], "device")}" if sent[:devices].positive?
    parts << "an email to #{Current.member.email_address}" if sent[:email]
    message = parts.any? ? "Sent #{parts.to_sentence}." : "Nothing to send: turn push on for a device first."
    redirect_to notification_settings_path, notice: message, status: :see_other
  end
end
