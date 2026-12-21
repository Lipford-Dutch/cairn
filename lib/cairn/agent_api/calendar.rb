module Cairn
  class AgentApi
    # A project's calendar events and its automatic check-ins.
    module Calendar
      def create_calendar_event(project_id:, **details)
        event = CalendarEvent.schedule(project: find("project", project_id), by: agent, **event_details(details))
        invalid!(event) unless event.persisted?
        Shapes.calendar_event(event)
      end

      def update_calendar_event(calendar_event_id:, **changes)
        event = find("calendar_event", calendar_event_id)
        event.revise(by: agent, **event_details(changes)) || invalid!(event)
        Shapes.calendar_event(event.reload)
      end

      def delete_calendar_event(calendar_event_id:)
        event = find("calendar_event", calendar_event_id)
        event.remove(by: agent)
        deleted(event)
      end

      def create_check_in(project_id:, question:, **details)
        check_in = CheckIn.start(project: find("project", project_id), by: agent, question: Input.text("question", question, required: true),
          **check_in_details(details))
        invalid!(check_in) unless check_in.persisted?
        Shapes.check_in(check_in, for_member: agent)
      end

      def update_check_in(check_in_id:, question: nil, paused: nil, **changes)
        check_in = find("check_in", check_in_id)
        paused = Input.boolean("paused", paused)
        details = check_in_details(changes)
        details[:question] = Input.text("question", question) unless question.nil?
        check_in.revise(by: agent, **details) || invalid!(check_in) if details.any?
        check_in.pause!(by: agent) if paused == true
        check_in.resume!(by: agent) if paused == false && check_in.paused?
        Shapes.check_in(check_in.reload, for_member: agent)
      end

      def delete_check_in(check_in_id:)
        check_in = find("check_in", check_in_id)
        check_in.remove(by: agent)
        deleted(check_in)
      end

      private
        def event_details(given)
          details = {}
          details[:title] = Input.text("title", given[:title], required: true) if given.key?(:title)
          details[:description] = html(Input.text("description", given[:description]).to_s) if given.key?(:description)
          details[:starts_at] = Input.time("starts_at", given[:starts_at], required: true) if given.key?(:starts_at)
          details[:ends_at] = Input.time("ends_at", given[:ends_at], required: true) if given.key?(:ends_at)
          details[:all_day] = Input.boolean("all_day", given[:all_day]) || false if given.key?(:all_day)
          details[:location] = Input.text("location", given[:location]) if given.key?(:location)
          details[:url] = Input.text("url", given[:url]) if given.key?(:url)
          if given.key?(:recurrence_rule)
            details[:recurrence_rule] = Input.choice("recurrence_rule", given[:recurrence_rule], CalendarEvent::RECURRENCE_RULES) || "none"
          end
          details[:recurrence_until] = Input.date("recurrence_until", given[:recurrence_until]) if given.key?(:recurrence_until)
          details[:attendee_ids] = Input.ids("attendee_ids", given[:attendee_ids]) if given.key?(:attendee_ids)
          details
        end

        def check_in_details(given)
          details = {}
          details[:frequency] = Input.choice("frequency", given[:frequency], CheckIn::FREQUENCIES) if given[:frequency]
          details[:days_of_week] = Input.text("days_of_week", given[:days_of_week]) if given[:days_of_week]
          details[:ask_time] = Input.text("ask_time", given[:ask_time]) if given[:ask_time]
          details[:timezone] = Input.text("timezone", given[:timezone]) if given[:timezone]
          details[:day_of_month] = Input.integer("day_of_month", given[:day_of_month]) if given.key?(:day_of_month)
          details[:participant_ids] = Input.ids("participant_ids", given[:participant_ids]) if given.key?(:participant_ids)
          details
        end
    end
  end
end
