# "What is next" across every active project a member can see, built to be
# read at a glance: one row per project (pinned ones first), each board's
# columns with how many cards are in them, every in-progress card with its
# next unticked step (or the top waiting card when nothing is in progress),
# and how many to-dos are open. A fixed number of queries however many
# projects, boards or cards there are.
#
#   Overview.new(member).rows  # => [Overview::Row]
class Overview
  # How many in-progress cards a board shows before "and N more".
  CARDS_SHOWN = 5
  FILTERS = %w[ all pinned overdue active_agents on_hold ].freeze

  Row = Data.define(:project, :pinned, :boards, :open_todos, :overdue_todos, :held_todos, :overdue_cards, :held_cards, :overdue_items) do
    def empty?
      boards.empty? && open_todos.zero?
    end

    def overdue?
      overdue_todos.positive? || overdue_cards.positive?
    end

    def overdue_count
      overdue_todos + overdue_cards
    end

    def on_hold?
      held_todos.positive? || held_cards.positive?
    end

    def in_progress_count
      boards.sum { |line| line.cards.size + line.more }
    end

    def overdue_board
      boards.find { |line| line.overdue_count.positive? }&.board
    end
  end

  BoardLine = Data.define(:board, :columns, :cards, :more, :waiting_card, :overdue_count)
  ColumnCount = Data.define(:column, :count, :stage)
  CardLine = Data.define(:card, :column, :next_step, :done, :total) do
    def overdue?
      card.due_on.present? && card.due_on < Date.current
    end
  end
  OverdueItem = Data.define(:kind, :record, :title, :due_on, :context)

  def initialize(member)
    @member = member
    @access = Access.new(member)
  end

  def rows(filter: "all")
    @all_rows ||= build_rows

    filtered = case filter.to_s
    when "pinned" then @all_rows.select(&:pinned)
    when "overdue" then @all_rows.select(&:overdue?)
    when "active_agents"
      active_ids = active_work_requests.map(&:project_id).to_set
      @all_rows.select { |row| active_ids.include?(row.project.id) }
    when "on_hold" then @all_rows.select(&:on_hold?)
    else @all_rows
    end

    return filtered unless filter.to_s == "overdue"

    attach_overdue_items(filtered)
  end

  def active_work_requests
    @active_work_requests ||= begin
      if project_ids.empty?
        []
      else
        WorkRequest.unfinished
          .where(project_id: project_ids)
          .includes(:project, { agent: :owned_by }, :requested_by)
          .order(Arel.sql("CASE status WHEN 'started' THEN 0 ELSE 1 END"), :created_at, :id)
          .to_a
      end
    end
  end

  private
    def build_rows
      pinned = Pin.where(member: @member, project_id: project_ids).pluck(:project_id).to_set
      rows = projects.map do |project|
        lines = board_lines(project)
        Row.new(
          project: project,
          pinned: pinned.include?(project.id),
          boards: lines,
          open_todos: open_todos[project.id] || 0,
          overdue_todos: overdue_todos[project.id] || 0,
          held_todos: held_todos[project.id] || 0,
          overdue_cards: lines.sum(&:overdue_count),
          held_cards: held_cards[project.id] || 0,
          overdue_items: []
        )
      end
      # Pinned first, empty projects last, by name within each.
      rows.each_with_index.sort_by { |row, index| [ row.pinned ? 0 : 1, row.empty? ? 1 : 0, index ] }.map(&:first)
    end

    def attach_overdue_items(rows)
      return rows if rows.empty?

      cards_by_project = if open_column_ids.empty?
        {}
      else
        Card.active.where(column_id: open_column_ids).where(due_on: ...Date.current)
          .includes(:board, :column).order(:due_on, :id).to_a.group_by { |card| card.board.project_id }
      end

      todos_by_project = if todo_project_ids.empty?
        {}
      else
        Todo.open.joins(:todo_list)
          .where(todo_lists: { project_id: todo_project_ids, archived_at: nil })
          .where(due_on: ...Date.current)
          .includes(:todo_list).order(:due_on, :id).to_a.group_by { |todo| todo.todo_list.project_id }
      end

      rows.map do |row|
        items = cards_by_project.fetch(row.project.id, []).map do |card|
          OverdueItem.new(kind: :card, record: card, title: card.title, due_on: card.due_on,
            context: "#{card.board.name} · #{card.column.name}")
        end + todos_by_project.fetch(row.project.id, []).map do |todo|
          OverdueItem.new(kind: :todo, record: todo, title: todo.title, due_on: todo.due_on,
            context: todo.todo_list.name)
        end
        row.with(overdue_items: items.sort_by { |item| [ item.due_on, item.title.downcase ] })
      end
    end

    def projects
      @projects ||= @access.team_projects.active.by_name.to_a
    end

    def project_ids
      projects.map(&:id)
    end

    def board_project_ids
      @board_project_ids ||= projects.select { |project| project.tool_enabled?(:boards) }.map(&:id)
    end

    def todo_project_ids
      @todo_project_ids ||= projects.select { |project| project.tool_enabled?(:todos) }.map(&:id)
    end

    def boards
      @boards ||= board_project_ids.empty? ? [] : Board.active.where(project_id: board_project_ids).by_name.to_a
    end

    def boards_by_id
      @boards_by_id ||= boards.index_by(&:id)
    end

    def columns
      @columns ||= boards.empty? ? {} : Column.where(board_id: boards.map(&:id)).ordered.to_a.group_by(&:board_id)
    end

    def finishing_columns
      @finishing_columns ||= boards.to_h { |board| [ board.id, board.finishing_column(columns.fetch(board.id, [])) ] }
    end

    def stage_for(board_id, column)
      Board::Stage.for(column, columns: columns.fetch(board_id, []), finishing_column: finishing_columns[board_id])
    end

    def open_column_ids
      @open_column_ids ||= columns.flat_map do |board_id, list|
        list.reject { |column| stage_for(board_id, column) == :finished }.map(&:id)
      end
    end

    def card_counts
      @card_counts ||= boards.empty? ? {} : Card.active.where(board_id: boards.map(&:id)).group(:column_id).count
    end

    def overdue_cards_by_board
      @overdue_cards_by_board ||= open_column_ids.empty? ? {} : Card.active.where(column_id: open_column_ids).where(due_on: ...Date.current).group(:board_id).count
    end

    def held_cards
      @held_cards ||= open_column_ids.empty? ? {} : Card.active.joins(:board).where(column_id: open_column_ids, on_hold: true).group("boards.project_id").count
    end

    def board_lines(project)
      project_boards = boards.select { |board| board.project_id == project.id }
      show_waiting = idle_project_ids.include?(project.id)
      waiting_shown = false

      project_boards.map do |board|
        waiting = if show_waiting && !waiting_shown
          card = top_waiting_card(board)
          waiting_shown = true if card
          card && card_line(card)
        end
        board_line(board, waiting_card: waiting)
      end
    end

    def board_line(board, waiting_card: nil)
      list = columns.fetch(board.id, [])
      counts = list.map { |column| ColumnCount.new(column, card_counts[column.id] || 0, stage_for(board.id, column)) }
      working = working_cards(board)
      BoardLine.new(
        board: board,
        columns: counts,
        cards: working.first(CARDS_SHOWN).map { |card| card_line(card) },
        more: [ working.size - CARDS_SHOWN, 0 ].max,
        waiting_card: waiting_card,
        overdue_count: overdue_cards_by_board[board.id] || 0
      )
    end

    # Active cards in every in-progress column, by column then place.
    def in_progress_cards
      @in_progress_cards ||= begin
        ids = columns.flat_map do |board_id, list|
          list.select { |column| stage_for(board_id, column) == :in_progress }.map(&:id)
        end
        ids.empty? ? {} : Card.active.where(column_id: ids).ordered.includes(:assignees).to_a.group_by(&:column_id)
      end
    end

    # Projects with boards that have no cards in progress, so they can show
    # their top waiting card instead of looking empty.
    def idle_project_ids
      @idle_project_ids ||= begin
        busy = boards.select { |board| working_cards(board).any? }.map(&:project_id).to_set
        board_project_ids.reject { |id| busy.include?(id) }.to_set
      end
    end

    # First waiting card for each idle project's boards, in one query.
    def waiting_cards_by_column
      @waiting_cards_by_column ||= begin
        ids = boards.select { |board| idle_project_ids.include?(board.project_id) }.filter_map do |board|
          first = columns.fetch(board.id, []).first
          first&.id if first && stage_for(board.id, first) == :waiting
        end
        ids.empty? ? {} : Card.active.where(column_id: ids).ordered.includes(:assignees).to_a.group_by(&:column_id)
      end
    end

    def top_waiting_card(board)
      first = columns.fetch(board.id, []).first
      return nil unless first && stage_for(board.id, first) == :waiting

      waiting_cards_by_column.fetch(first.id, []).first
    end

    # A board's in-progress cards, column by column.
    def working_cards(board)
      columns.fetch(board.id, []).flat_map { |column| in_progress_cards.fetch(column.id, []) }
    end

    def card_line(card)
      card_steps = steps.fetch(card.id, [])
      column = columns.fetch(card.board_id).find { |c| c.id == card.column_id }
      CardLine.new(card, column, card_steps.find { |step| !step.completed? }, card_steps.count(&:completed?), card_steps.size)
    end

    # Steps of the cards shown (in-progress and idle top-waiting), in order.
    def steps
      @steps ||= begin
        shown = boards.flat_map { |board| working_cards(board).first(CARDS_SHOWN) }
        idle_shown = boards.select { |board| idle_project_ids.include?(board.project_id) }.filter_map { |board| top_waiting_card(board) }
        ids = (shown + idle_shown).map(&:id).uniq
        ids.empty? ? {} : Step.where(card_id: ids).ordered.includes(:assignee).to_a.group_by(&:card_id)
      end
    end

    def open_todo_scope
      Todo.open.joins(:todo_list).where(todo_lists: { project_id: todo_project_ids, archived_at: nil }).group("todo_lists.project_id")
    end

    def open_todos
      @open_todos ||= todo_project_ids.empty? ? {} : open_todo_scope.count
    end

    def held_todos
      @held_todos ||= todo_project_ids.empty? ? {} : open_todo_scope.where(on_hold: true).count
    end

    def overdue_todos
      @overdue_todos ||= todo_project_ids.empty? ? {} : open_todo_scope.where(due_on: ...Date.current).count
    end
end
