# Renders a CalendarFeed as an RFC 5545 VCALENDAR document (.ics) containing
# VEVENTs for CalendarEvents (including RRULE) plus due-dated Cards, Steps, and
# Todos within the feed's Access-filtered project scope.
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
      events.includes(:project, :rich_text_description)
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
          description = event.formatted_text&.to_plain_text.to_s.strip
          lines << "DESCRIPTION:#{escape_text(description)}" if description.present?
          lines << "LOCATION:#{escape_text(event.location)}" if event.location.present?
          lines << "URL:#{event.url}" if event.url.present?
          lines << "END:VEVENT"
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
            description: "#{card.project.name} · #{card.board.name} · #{card.column.name}"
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
            description: "#{step.project.name} · #{step.card.title} · #{step.card.column.name}"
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
            description: "#{todo.project.name} · #{todo.todo_list.name}"
          )
        end
    end

    def append_due_vevent(lines, uid:, stamp:, due_on:, summary:, description:)
      lines << "BEGIN:VEVENT"
      lines << "UID:#{uid}"
      lines << "DTSTAMP:#{format_utc(stamp)}"
      lines << "DTSTART;VALUE=DATE:#{format_date(due_on)}"
      lines << "DTEND;VALUE=DATE:#{format_date(due_on + 1.day)}"
      lines << "SUMMARY:#{escape_text(summary)}"
      lines << "DESCRIPTION:#{escape_text(description)}" if description.present?
      lines << "END:VEVENT"
    end

    def build_rrule(event)
      base = RRULE_MAP[event.recurrence_rule]
      return nil unless base

      if event.recurrence_until.present?
        until_part = event.all_day? ? format_date(event.recurrence_until) : format_utc(event.recurrence_until.in_time_zone.end_of_day)
        "#{base};UNTIL=#{until_part}"
      else
        base
      end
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
