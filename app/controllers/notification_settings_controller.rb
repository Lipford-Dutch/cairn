# The signed-in member's notification settings: push on this device, their
# devices, and push, email or neither for each kind of notification.
class NotificationSettingsController < ApplicationController
  def show
    @member = Current.member
    @devices = @member.push_subscriptions.newest_first
  end

  def update
    NotificationPreference.choose(Current.member, params.fetch(:preferences, {}).permit(Notification::KINDS.map { |kind| { kind => %i[ push email ] } }))
    redirect_to notification_settings_path, notice: "Your choices are saved.", status: :see_other
  end
end
