# Formatting and URL helpers for the Calendar grid, agenda, and event pages.
module CalendarsHelper
  DAY_NAMES = %w[ Sun Mon Tue Wed Thu Fri Sat ].freeze
  # What a phone has room for at the top of a narrow column.
  SHORT_DAY_NAMES = %w[ Su Mo Tu We Th Fr Sa ].freeze

  FILTER_OPTIONS = [
    [ "all", "All" ],
    [ "mine", "Mine" ],
    [ "events", "Events" ],
    [ "milestones", "Milestones" ],
    [ "cards", "Cards" ],
    [ "todos", "To-dos" ]
  ].freeze

  # Builds a calendar path preserving view, start, and filter parameters.
  def calendar_nav_path(project: nil, view: @view, start: @grid.start_date, filter: @grid.filter)
    query = {
      view: (view == "agenda" ? "agenda" : nil),
      start: start.to_date.iso8601,
      filter: (filter.to_s == "all" ? nil : filter.to_s)
    }.compact

    project ? project_calendar_path(project, query) : calendar_path(query)
  end

  # Where a projected calendar item links when clicked.
  def calendar_item_path(item)
    case item.kind
    when :event then project_calendar_event_path(item.project, item.record)
    when :milestone then project_milestone_path(item.project, item.record)
    when :card then project_card_path(item.project, item.record)
    when :step then project_card_path(item.project, item.record.card, anchor: dom_id(item.record))
    when :todo then project_todo_path(item.project, item.record)
    end
  end

  # On anything the server lays out by the viewer's day: the zone it used, as
  # the browser sent it, so time_zone_controller.js can ask again when the
  # browser is in another.
  def viewer_zone_attributes
    tag.attributes(data: { time_zone_target: "laidOut", time_zone_used: cookies[ViewerTimeZone::COOKIE].to_s })
  end

  # Compact range label for the 6-week window, e.g. "2026-12-06 to 2027-01-16".
  def calendar_range_label(grid)
    "#{grid.start_date.strftime("%b %-d")} – #{grid.end_date.strftime("%b %-d, %Y")}"
  end

  # Month boundary ribbon label for the 1st of a month, e.g. "Jan 1, 2027";
  # a phone leaves out the year.
  def calendar_month_ribbon(date)
    safe_join([ date.strftime("%b %-d"), tag.span(date.strftime(", %Y"), class: "calendar-cell__ribbon-year") ])
  end

  # A weekday's name at the top of a calendar grid: "Sun", or "Su" on a phone.
  def calendar_weekday_name(index)
    safe_join([ tag.span(DAY_NAMES[index], class: "calendar-grid__weekday-long"),
                tag.span(SHORT_DAY_NAMES[index], class: "calendar-grid__weekday-short") ])
  end

  # Human-readable schedule summary for a CalendarEvent detail page. Times
  # read in the reader's own zone (event_time_controller.js); without script
  # they read in Cairn's zone, which is named.
  def calendar_event_schedule(event)
    if event.all_day?
      if event.multi_day?
        "#{l(event.starts_at.to_date, format: :cairn)} to #{l(event.ends_at.to_date, format: :cairn)} (all day)"
      else
        "#{l(event.starts_at.to_date, format: :cairn)} (all day)"
      end
    elsif event.multi_day?
      safe_join([ event_time_tag(event.starts_at, "#{l(event.starts_at, format: :cairn)} #{zone_label(event.starts_at)}"), " to ",
                  event_time_tag(event.ends_at, "#{l(event.ends_at, format: :cairn)} #{zone_label(event.ends_at)}") ])
    else
      event_time_tag(event.starts_at, "#{l(event.starts_at, format: :cairn)} to #{event.ends_at.strftime("%H:%M")} #{zone_label(event.ends_at)}",
        format: "range", end_at: event.ends_at)
    end
  end

  # Compact leading time for a timed event inside a calendar cell, in the
  # reader's own zone.
  def calendar_event_time_label(item)
    return if item.all_day || item.starts_at.nil?

    event_time_tag(item.starts_at, item.starts_at.strftime("%H:%M"), format: "time", class: "calendar-entry__time")
  end

  # The zone Cairn's own times are in, as people read it: "EST", "UTC".
  def zone_label(time = Time.current)
    time.in_time_zone.strftime("%Z")
  end

  def event_time_tag(time, text, format: "datetime", end_at: nil, **options)
    tag.time(text, datetime: time.iso8601, **options,
      data: { local_time: "off", controller: "event-time", event_time_format_value: format,
              event_time_end_value: end_at&.iso8601 }.compact)
  end

  # The start or end field of an event's form: a plain date for an all-day
  # event, a date and time otherwise. all_day_controller.js switches it.
  def calendar_event_bound_field(form, field, event)
    time = event.public_send(field)
    options = { required: true, data: { all_day_target: "field" } }
    if event.all_day?
      form.date_field field, value: time&.to_date&.iso8601, **options
    else
      form.datetime_local_field field, value: datetime_local_value(time), **options
    end
  end

  # Formats a datetime for HTML datetime-local input.
  def datetime_local_value(time)
    time&.strftime("%Y-%m-%dT%H:%M")
  end

  # Returns the URL string only if it parses as an http:// or https:// URI.
  def safe_event_url(url)
    return if url.blank?

    uri = URI.parse(url)
    uri.to_s if (uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)) && uri.host.present?
  rescue URI::InvalidURIError
    nil
  end
end
