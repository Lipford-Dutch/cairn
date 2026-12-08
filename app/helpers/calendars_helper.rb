# Formatting and URL helpers for the Calendar grid, agenda, and event pages.
module CalendarsHelper
  DAY_NAMES = %w[ Sun Mon Tue Wed Thu Fri Sat ].freeze

  FILTER_OPTIONS = [
    [ "all", "All" ],
    [ "events", "Events" ],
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
    when :card then project_card_path(item.project, item.record)
    when :step then project_card_path(item.project, item.record.card, anchor: dom_id(item.record))
    when :todo then project_todo_path(item.project, item.record)
    end
  end

  # Compact range label for the 6-week window, e.g. "2026-12-06 to 2027-01-16".
  def calendar_range_label(grid)
    "#{grid.start_date.strftime("%b %-d")} – #{grid.end_date.strftime("%b %-d, %Y")}"
  end

  # Month boundary ribbon label for the 1st of a month, e.g. "Jan 1, 2027".
  def calendar_month_ribbon(date)
    date.strftime("%b %-d, %Y")
  end

  # Human-readable schedule summary for a CalendarEvent detail page.
  def calendar_event_schedule(event)
    if event.all_day?
      if event.multi_day?
        "#{l(event.starts_at.to_date, format: :cairn)} to #{l(event.ends_at.to_date, format: :cairn)} (all day)"
      else
        "#{l(event.starts_at.to_date, format: :cairn)} (all day)"
      end
    elsif event.multi_day?
      "#{l(event.starts_at, format: :cairn)} to #{l(event.ends_at, format: :cairn)}"
    else
      "#{l(event.starts_at, format: :cairn)} – #{event.ends_at.strftime("%H:%M")}"
    end
  end

  # Compact leading time string for timed events inside calendar cells.
  def calendar_event_time_label(item)
    return if item.all_day || item.starts_at.nil?

    item.starts_at.strftime("%H:%M")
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
