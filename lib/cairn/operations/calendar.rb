module Cairn
  module Operations
    # Calendar events and automatic check-ins.
    module Calendar
      extend Operation::Catalog

      TOOL = "manage_calendar".freeze
      CHECK_INS = "manage_check_ins".freeze
      EVENT = {
        description: text("What it is about, in Markdown or plain text"), all_day: flag("Whether it lasts whole days"),
        location: text("Where it is"), url: text("A web address for it"),
        recurrence_rule: choice(CalendarEvent::RECURRENCE_RULES, "How often it repeats"), recurrence_until: date("The last day it repeats"),
        attendee_ids: ids("The members who attend")
      }.freeze
      SCHEDULE = {
        frequency: choice(CheckIn::FREQUENCIES, "How often to ask"), days_of_week: text("Which days, as 0 (Sunday) to 6, comma-separated"),
        ask_time: text("When to ask, as HH:MM"), timezone: text("In which time zone (Cairn's own when not given)"),
        day_of_month: { type: "integer", minimum: 1, maximum: 31, description: "For monthly: the day of the month (the month's last day when it is shorter)" },
        participant_ids: ids("The members asked")
      }.freeze

      operation "create_calendar_event", "Adds an event to a project's calendar. Times are ISO 8601; one with no offset is in Cairn's time zone.",
        tool: TOOL, covers: %w[ calendar_events#create ],
        params: { project_id: id!("The project's id"), title: text!("The title"), starts_at: text!("When it starts, like 2026-12-25T09:30"),
          ends_at: text!("When it ends"), **EVENT },
        routes: [ [ "POST", "projects/:project_id/calendar_events" ] ]

      operation "update_calendar_event", "Edits a calendar event.",
        tool: TOOL, covers: %w[ calendar_events#update ], versioned: [ "calendar_event", :calendar_event_id ], idempotent: true,
        params: { calendar_event_id: id!("The event's id"), title: text("New title"), starts_at: text("New start"), ends_at: text("New end"), **EVENT },
        routes: [ [ "PATCH", "calendar_events/:calendar_event_id" ] ]

      operation "delete_calendar_event", "Deletes a calendar event for good.",
        scope: "manage", tool: TOOL, covers: %w[ calendar_events#destroy ], destructive: true,
        params: { calendar_event_id: id!("The event's id") }, routes: [ [ "DELETE", "calendar_events/:calendar_event_id" ] ]

      operation "answer_check_in", "Posts or updates your answer to a project's automatic check-in for the current round " \
          "(or an explicit YYYY-MM-DD asked_on date). Markdown or plain text.",
        covers: %w[ check_in_answers#create check_in_answers#update ], idempotent: true,
        params: { check_in_id: id!("The check-in's id"), body: text!("Your answer, in Markdown or plain text"),
          asked_on: { type: "string", description: "Optional YYYY-MM-DD date for the round (defaults to the current round)" } },
        routes: [ [ "POST", "check_ins/:check_in_id/answers" ] ] do |api, check_in_id:, **answer|
        api.answer_check_in(check_in_id, **answer)
      end

      operation "create_check_in", "Starts an automatic check-in: a question asked on a schedule.",
        scope: "manage", tool: CHECK_INS, covers: %w[ check_ins#create ],
        params: { project_id: id!("The project's id"), question: text!("The question"), **SCHEDULE }, routes: [ [ "POST", "projects/:project_id/check_ins" ] ]

      operation "update_check_in", "Edits a check-in, or pauses or resumes it.",
        scope: "manage", tool: CHECK_INS, covers: %w[ check_ins#update check_ins#pause check_ins#resume ], versioned: [ "check_in", :check_in_id ], idempotent: true,
        params: { check_in_id: id!("The check-in's id"), question: text("New question"), paused: flag("true to pause it, false to resume it"), **SCHEDULE },
        routes: [ [ "PATCH", "check_ins/:check_in_id" ] ]

      operation "delete_check_in", "Deletes a check-in and every answer to it.",
        scope: "manage", tool: CHECK_INS, covers: %w[ check_ins#destroy ], destructive: true,
        params: { check_in_id: id!("The check-in's id") }, routes: [ [ "DELETE", "check_ins/:check_in_id" ] ]
    end
  end
end
