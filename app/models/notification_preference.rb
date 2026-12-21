# How a member hears about one kind of notification: push, email, both or
# neither. A missing row means both, so a new member hears everything.
class NotificationPreference < ApplicationRecord
  # What each kind means, as the settings page names it.
  KIND_LABELS = {
    "assigned" => "A card, step or to-do is given to you",
    "mentioned" => "Someone @mentions you",
    "posted" => "A new message is posted",
    "commented" => "A comment on something you are assigned to, wrote or commented on",
    "work" => "Work you asked an agent for finishes or fails",
    "check_in" => "An automatic check-in asks you a question"
  }.freeze

  belongs_to :member

  validates :kind, inclusion: { in: Notification::KINDS }, uniqueness: { scope: :member_id }

  # Saves the member's choices, given as { kind => { push: "1", email: "0" } };
  # a kind left out of the form keeps nothing on.
  def self.choose(member, choices)
    choices = choices.to_h.stringify_keys
    transaction do
      Notification::KINDS.each do |kind|
        chosen = choices.fetch(kind, {}).to_h.stringify_keys
        preference = member.notification_preferences.find_or_initialize_by(kind: kind)
        preference.update!(push: chosen["push"] == "1", email: chosen["email"] == "1")
      end
    end
  end
end
