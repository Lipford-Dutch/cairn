# Renders a CalendarFeed as an RFC 5545 VCALENDAR document (.ics) containing
# VEVENTs for CalendarEvents (including RRULE) plus due-dated Cards, Steps, and
# Todos within the feed's Access-filtered project scope. Each entry links back
# to its page in Cairn (URL, when the feed knows the address it was fetched
# at), and an event lists its attendees.
class Calendar::Ics
  CRLF = "\r\n".freeze
  MAX_OCTETS = 75

  RRULE_MAP = {
    "daily" => "FREQ=DAILY",
    "weekly" => "FREQ=WEEKLY",
    "biweekly" => "FREQ=WEEKLY;INTERVAL=2",
    "monthly" => "FREQ=MONTHLY",
    "yearly" => "FREQ=YEARLY"
  }.freeze

  def initialize(feed, host: nil)
    @feed = feed
    @member = feed.member
    @access = Access.new(@member)
    @host = host
  end

  def render
    lines = [
      "BEGIN:VCALENDAR",
      "VERSION:2.0",
      "PRODID:-//Cairn//Calendar//EN",
      "CALSCALE:GREGORIAN",
      "METHOD:PUBLISH",
      "X-WR-CALNAME:#{escape_text(calendar_name)}"
    ]
    append_time_zone(lines)

    if visible_project_ids.any?
      append_events(lines)
      append_milestones(lines)
      append_cards(lines)
      append_steps(lines)
      append_todos(lines)
    end

    lines << "END:VCALENDAR"
    lines.map { |line| fold_line(line) }.join(CRLF) + CRLF
  end

  private
    def calendar_name
      @feed.project ? "#{@feed.project.name} · Cairn" : "Cairn Calendar"
    end

    def visible_project_ids
      @visible_project_ids ||= if @feed.project
        @access.team_on?(@feed.project) ? [ @feed.project.id ] : []
      else
        @access.team_projects.ids
      end
    end

    def events
      CalendarEvent.where(project_id: visible_project_ids)
    end

    # Repeating events are written in local time, so that 9:00 stays 9:00
    # when the clocks change; RFC 5545 then wants the zone defined here.
    def append_time_zone(lines)
      return unless Calendar::IcsTimeZone.needed?

      first = events.where(all_day: false).where.not(recurrence_rule: "none").minimum(:starts_at)
      lines.concat(Calendar::IcsTimeZone.new(from: first).lines) if first
    end

    def append_events(lines)
      events.includes(:project, :rich_text_description, attendees: :owned_by)
        .chronological
        .find_each do |event|
          lines << "BEGIN:VEVENT"
          lines << "UID:cairn-event-#{event.id}@cairn"
          lines << "DTSTAMP:#{format_utc(event.updated_at)}"
          if event.all_day?
            lines << "DTSTART;VALUE=DATE:#{format_date(event.starts_at.to_date)}"
            lines << "DTEND;VALUE=DATE:#{format_date(event.ends_at.to_date + 1.day)}"
          else
            lines << "DTSTART#{format_time(event.starts_at, event)}"
            lines << "DTEND#{format_time(event.ends_at, event)}"
          end
          if (rrule = build_rrule(event))
            lines << "RRULE:#{rrule}"
          end
          lines << "SUMMARY:#{escape_text(event.title)}"
          # One URL per entry: Cairn's page. The event's own link goes in the text.
          description = [ event.formatted_text&.to_plain_text.to_s.strip, event.url ].compact_blank.join("\n\n")
          lines << "DESCRIPTION:#{escape_text(description)}" if description.present?
          lines << "LOCATION:#{escape_text(event.location)}" if event.location.present?
          append_url(lines, routes.project_calendar_event_path(event.project, event))
          event.attendees.each { |member| lines << attendee(member) }
          lines << "END:VEVENT"
        end
    end

    def append_milestones(lines)
      Milestone.where(project_id: visible_project_ids)
        .where.not(due_on: nil)
        .includes(:project)
        .find_each do |milestone|
          append_due_vevent(
            lines,
            uid: "cairn-milestone-#{milestone.id}@cairn",
            stamp: milestone.updated_at,
            due_on: milestone.due_on,
            summary: "[Milestone] #{milestone.name}",
            description: milestone.project.name,
            path: routes.project_milestone_path(milestone.project, milestone)
          )
        end
    end

    def append_cards(lines)
      Card.joins(:board)
        .where(boards: { project_id: visible_project_ids })
        .where(archived_at: nil, trashed_at: nil)
        .where.not(due_on: nil)
        .includes(:column, board: :project)
        .find_each do |card|
          append_due_vevent(
            lines,
            uid: "cairn-card-#{card.id}@cairn",
            stamp: card.updated_at,
            due_on: card.due_on,
            summary: "[Card] #{card.title}",
            description: "#{card.project.name} · #{card.board.name} · #{card.column.name}",
            path: routes.project_card_path(card.project, card)
          )
        end
    end

    def append_steps(lines)
      Step.joins(card: :board)
        .where(boards: { project_id: visible_project_ids })
        .where(cards: { archived_at: nil, trashed_at: nil })
        .where(completed_at: nil)
        .where.not(due_on: nil)
        .includes(card: [ :column, { board: :project } ])
        .find_each do |step|
          append_due_vevent(
            lines,
            uid: "cairn-step-#{step.id}@cairn",
            stamp: step.updated_at,
            due_on: step.due_on,
            summary: "[Step] #{step.title}",
            description: "#{step.project.name} · #{step.card.title} · #{step.card.column.name}",
            path: routes.project_card_path(step.project, step.card, anchor: ActionView::RecordIdentifier.dom_id(step))
          )
        end
    end

    def append_todos(lines)
      Todo.joins(:todo_list)
        .where(todo_lists: { project_id: visible_project_ids, archived_at: nil })
        .where(completed_at: nil, trashed_at: nil)
        .where.not(due_on: nil)
        .includes(todo_list: :project)
        .find_each do |todo|
          append_due_vevent(
            lines,
            uid: "cairn-todo-#{todo.id}@cairn",
            stamp: todo.updated_at,
            due_on: todo.due_on,
            summary: "[To-do] #{todo.title}",
            description: "#{todo.project.name} · #{todo.todo_list.name}",
            path: routes.project_todo_path(todo.project, todo)
          )
        end
    end

    def append_due_vevent(lines, uid:, stamp:, due_on:, summary:, description:, path:)
      lines << "BEGIN:VEVENT"
      lines << "UID:#{uid}"
      lines << "DTSTAMP:#{format_utc(stamp)}"
      lines << "DTSTART;VALUE=DATE:#{format_date(due_on)}"
      lines << "DTEND;VALUE=DATE:#{format_date(due_on + 1.day)}"
      lines << "SUMMARY:#{escape_text(summary)}"
      lines << "DESCRIPTION:#{escape_text(description)}" if description.present?
      append_url(lines, path)
      lines << "END:VEVENT"
    end

    def routes
      Rails.application.routes.url_helpers
    end

    # The page in Cairn, as an absolute address; none when the feed was
    # rendered without one (not through a request, and no CAIRN_URL).
    def append_url(lines, path)
      base = @host.presence || Cairn::Deployment.base_url
      lines << "URL;VALUE=URI:#{base.to_s.chomp("/")}#{path}" if base.present?
    end

    # An attendee by name; a person by their address, an agent (which has
    # none) by a name only Cairn uses.
    def attendee(member)
      name = escape_param(member.display_name)
      address = member.person? && member.email_address.present? ? "mailto:#{member.email_address}" : "urn:cairn:member:#{member.id}"
      "ATTENDEE;CN=#{name};CUTYPE=#{member.person? ? "INDIVIDUAL" : "UNKNOWN"};PARTSTAT=ACCEPTED:#{address}"
    end

    # A parameter value: quoted, with the characters RFC 6868 cannot carry dropped.
    def escape_param(text)
      %("#{text.to_s.delete("\"\r\n")}")
    end

    def build_rrule(event)
      base = RRULE_MAP[event.recurrence_rule]
      return nil unless base

      base = "#{base};#{month_end_rule(event)}" if event.recurrence_rule == "monthly" && month_end_rule(event)

      if event.recurrence_until.present?
        until_part = event.all_day? ? format_date(event.recurrence_until) : format_utc(event.recurrence_until.in_time_zone.end_of_day)
        "#{base};UNTIL=#{until_part}"
      else
        base
      end
    end

    # Cairn repeats an event on the 29th to 31st on the month's last day when
    # the month is shorter; plain FREQ=MONTHLY would skip those months. The
    # latest of the 28th up to its day in each month is the same date.
    def month_end_rule(event)
      day = local_start(event).day
      "BYMONTHDAY=#{(28..day).to_a.join(",")};BYSETPOS=-1" if day > 28
    end

    # The start as DTSTART writes it: a date, Cairn's local time, or UTC.
    def local_start(event)
      return event.starts_at.to_date if event.all_day?

      event.recurring? && Calendar::IcsTimeZone.needed? ? event.starts_at.in_time_zone : event.starts_at.utc
    end

    # A time with the property's own punctuation: ":...Z" in UTC, or
    # ";TZID=...:" in Cairn's zone for an event that repeats.
    def format_time(time, event)
      return ":#{format_utc(time)}" unless event.recurring? && Calendar::IcsTimeZone.needed?

      ";TZID=#{Calendar::IcsTimeZone.id}:#{time.in_time_zone.strftime("%Y%m%dT%H%M%S")}"
    end

    def format_utc(time)
      time.utc.strftime("%Y%m%dT%H%M%SZ")
    end

    def format_date(date)
      date.strftime("%Y%m%d")
    end

    # RFC 5545 section 3.3.11 TEXT escaping.
    def escape_text(text)
      text.to_s
        .gsub("\\", "\\\\\\\\")
        .gsub("\r\n", "\n")
        .gsub("\r", "\n")
        .gsub("\n", "\\n")
        .gsub(";", "\\;")
        .gsub(",", "\\,")
    end

    # RFC 5545 section 3.1 line folding at 75 octets without splitting UTF-8 codepoints.
    def fold_line(line)
      return line if line.bytesize <= MAX_OCTETS

      chunks = []
      current = +""
      limit = MAX_OCTETS

      line.each_char do |char|
        if current.bytesize + char.bytesize > limit
          chunks << current
          current = +" #{char}"
        else
          current << char
        end
      end
      chunks << current unless current.empty?
      chunks.join(CRLF)
    end
end
