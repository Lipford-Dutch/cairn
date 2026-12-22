# Projects a member's schedule across a 6-week (or N-week) calendar window:
# single, multi-day, and recurring CalendarEvents, plus automatic due-date
# projections for active Cards, open Steps on active cards, and open Todos on
# active lists. Enforces Access#projects everywhere. The "mine" filter keeps
# what is the member's own: events they attend, and cards, steps and to-dos
# assigned to them.
#
# A timed event sits on its day in the viewer's zone (zone:, Cairn's own by
# default), as its time reads there, and "today" is the viewer's. All-day
# events and due dates are dates, not moments: they are the same day
# everywhere, and overdue goes by Cairn's zone as on every other page.
class Calendar::Grid
  FILTERS = %w[ all mine events cards todos milestones ].freeze
  DEFAULT_WEEKS = 6
  # The most a day in one zone can differ from the day in another: from -12 to
  # +14 hours is more than one day.
  ZONE_DAYS = 2

  Item = Data.define(:kind, :date, :title, :record, :project, :context, :starts_at, :ends_at, :all_day, :overdue) do
    def event?
      kind == :event
    end

    def card?
      kind == :card
    end

    def step?
      kind == :step
    end

    def todo?
      kind == :todo
    end

    def milestone?
      kind == :milestone
    end
  end

  attr_reader :member, :start_date, :weeks, :project, :filter, :board, :zone

  # board: narrows the grid to that board's due-dated cards and their steps
  # (the board's Calendar view), within its project.
  def initialize(member, start_date: nil, weeks: DEFAULT_WEEKS, project: nil, filter: :all, board: nil, zone: nil)
    @member = member
    @zone = zone || Time.zone
    @access = Access.new(member)
    @board = board
    @project = board ? board.project : project
    @weeks = [ weeks.to_i, 1 ].max
    @weeks = DEFAULT_WEEKS if @weeks > 12
    @start_date = parse_start_date(start_date).beginning_of_week(:sunday)
    @filter = board ? :cards : normalize_filter(filter)
  end

  def end_date
    @end_date ||= start_date + (weeks * 7 - 1).days
  end

  def days
    @days ||= (start_date..end_date).to_a
  end

  def weeks_rows
    @weeks_rows ||= days.each_slice(7).to_a
  end

  def prev_start_date
    start_date - weeks.weeks
  end

  def next_start_date
    start_date + weeks.weeks
  end

  def today
    zone.today
  end

  def items_by_date
    @items_by_date ||= build_items_by_date
  end

  def items_on(date)
    items_by_date[date] || []
  end

  def agenda_days
    @agenda_days ||= days.select { |day| items_on(day).any? }
  end

  def total_items_count
    @total_items_count ||= items_by_date.values.sum(&:size)
  end

  def empty?
    total_items_count.zero?
  end

  private
    def parse_start_date(value)
      return today if value.blank?
      return value.to_date if value.respond_to?(:to_date) && !value.is_a?(String)

      Date.iso8601(value.to_s)
    rescue ArgumentError, Date::Error
      today
    end

    def normalize_filter(value)
      str = value.to_s
      FILTERS.include?(str) ? str.to_sym : :all
    end

    def visible_project_ids
      @visible_project_ids ||= if project
        @access.team_on?(project) ? [ project.id ] : []
      else
        @access.team_projects.ids
      end
    end

    def build_items_by_date
      grouped = Hash.new { |h, k| h[k] = [] }
      return grouped if visible_project_ids.empty?

      project_events(grouped) if filter.in?(%i[ all mine events ])
      project_milestones(grouped) if !board && filter.in?(%i[ all milestones ])
      project_cards_and_steps(grouped) if filter.in?(%i[ all mine cards ])
      project_todos(grouped) if filter.in?(%i[ all mine todos ])

      grouped.each_value do |list|
        list.sort_by! { |item| sort_key(item) }
      end
      grouped
    end

    def project_events(grouped)
      # Wider than the days shown by what a zone can shift; each is then put
      # on its own days.
      from, to = start_date - ZONE_DAYS, end_date + ZONE_DAYS

      events = CalendarEvent.where(project_id: visible_project_ids)
        .where(
          "(recurrence_rule = 'none' AND starts_at <= :window_end AND ends_at >= :window_start) OR " \
          "(recurrence_rule != 'none' AND starts_at <= :window_end AND (recurrence_until IS NULL OR recurrence_until >= :start_date))",
          window_start: from.beginning_of_day, window_end: to.end_of_day, start_date: from
        )
        .includes(:project)
      events = events.where(id: CalendarEventAttendee.where(member: member).select(:calendar_event_id)) if mine?

      events.each do |event|
        event.occurrences_between(from, to).each do |occurrence|
          first_day, last_day = days_of(occurrence)
          # Only the days in view, however long the event is.
          [ first_day, start_date ].max.upto([ last_day, end_date ].min) do |date|
            grouped[date] << Item.new(
              kind: :event,
              date: date,
              title: event.title,
              record: event,
              project: event.project,
              context: event.location,
              starts_at: occurrence.starts_at,
              ends_at: occurrence.ends_at,
              all_day: event.all_day?,
              overdue: false
            )
          end
        end
      end
    end

    # The first and last day an occurrence is on. One that ends as a day
    # begins is not on that day.
    def days_of(occurrence)
      return [ occurrence.start_date, occurrence.end_date ] if occurrence.all_day?

      first_day = occurrence.starts_at.in_time_zone(zone).to_date
      ends_at = occurrence.ends_at.in_time_zone(zone)
      last_day = ends_at == ends_at.beginning_of_day ? ends_at.to_date - 1 : ends_at.to_date
      [ first_day, [ first_day, last_day ].max ]
    end

    def project_cards_and_steps(grouped)
      today = Date.current

      cards = Card.joins(:board).where(boards: { project_id: visible_project_ids })
      cards = cards.where(board_id: board.id) if board
      cards = cards.where(id: CardAssignment.where(member: member).select(:card_id)) if mine?
      cards
        .where(archived_at: nil, trashed_at: nil, due_on: start_date..end_date)
        .includes(:column, board: :project)
        .each do |card|
          grouped[card.due_on] << Item.new(
            kind: :card,
            date: card.due_on,
            title: card.title,
            record: card,
            project: card.project,
            context: card.column.name,
            starts_at: nil,
            ends_at: nil,
            all_day: true,
            overdue: card.due_on < today
          )
        end

      steps = Step.joins(card: :board).where(boards: { project_id: visible_project_ids })
      steps = steps.where(cards: { board_id: board.id }) if board
      steps = steps.where(assignee: member) if mine?
      steps
        .where(cards: { archived_at: nil, trashed_at: nil })
        .where(completed_at: nil, due_on: start_date..end_date)
        .includes(card: [ :column, { board: :project } ])
        .each do |step|
          grouped[step.due_on] << Item.new(
            kind: :step,
            date: step.due_on,
            title: step.title,
            record: step,
            project: step.project,
            context: "#{step.card.title} · #{step.card.column.name}",
            starts_at: nil,
            ends_at: nil,
            all_day: true,
            overdue: step.due_on < today
          )
        end
    end

    def project_todos(grouped)
      today = Date.current

      todos = Todo.joins(:todo_list)
      todos = todos.joins(:assignments).where(todo_assignments: { member_id: member.id }) if mine?
      todos
        .where(todo_lists: { project_id: visible_project_ids, archived_at: nil })
        .where(completed_at: nil, trashed_at: nil, due_on: start_date..end_date)
        .includes(todo_list: :project)
        .each do |todo|
          grouped[todo.due_on] << Item.new(
            kind: :todo,
            date: todo.due_on,
            title: todo.title,
            record: todo,
            project: todo.project,
            context: todo.todo_list.name,
            starts_at: nil,
            ends_at: nil,
            all_day: true,
            overdue: todo.due_on < today
          )
        end
    end

    def mine?
      filter == :mine
    end

    def project_milestones(grouped)
      today = Date.current
      milestones = Milestone.where(project_id: visible_project_ids, due_on: start_date..end_date).includes(:project).to_a
      return if milestones.empty?

      progress_map = Milestone.progress_for(milestones)
      milestones.each do |milestone|
        progress = progress_map[milestone.id] || Milestone::EMPTY_PROGRESS
        context = progress.total.positive? ? "#{progress.done} of #{progress.total} done" : "Milestone"
        grouped[milestone.due_on] << Item.new(
          kind: :milestone,
          date: milestone.due_on,
          title: milestone.name,
          record: milestone,
          project: milestone.project,
          context: context,
          starts_at: nil,
          ends_at: nil,
          all_day: true,
          overdue: milestone.due_on < today && !progress.complete?
        )
      end
    end

    def sort_key(item)
      kind_rank = case item.kind
      when :milestone then 0
      when :event then item.all_day ? 1 : 2
      when :card then 3
      when :step then 4
      when :todo then 5
      else 6
      end
      [ kind_rank, item.starts_at&.to_i || 0, item.title.downcase, item.record.id ]
    end
end
