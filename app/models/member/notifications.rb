# What a member is told and where (M10): their devices with push turned on,
# their choices per kind and what they have been sent. Agents have none of it.
module Member::Notifications
  extend ActiveSupport::Concern

  included do
    has_many :push_subscriptions, dependent: :delete_all
    has_many :notification_preferences, dependent: :delete_all
    has_many :notifications, dependent: :delete_all
  end

  # The member's choice for a kind, or the default (push and email on).
  def notification_preference(kind)
    notification_preferences.find { |preference| preference.kind == kind.to_s } ||
      NotificationPreference.new(member: self, kind: kind.to_s)
  end
end
