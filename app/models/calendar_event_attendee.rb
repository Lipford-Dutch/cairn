# Joins a member as an attendee of a CalendarEvent.
class CalendarEventAttendee < ApplicationRecord
  belongs_to :calendar_event
  belongs_to :member

  validates :member_id, uniqueness: { scope: :calendar_event_id }
end
