# "What is next" across every active project a member can see, built to be
# read at a glance: one row per project (pinned ones first), each board's
# columns with how many cards are in them, every in-progress card with its
# next unticked step, and how many to-dos are open. A fixed number of queries
# however many projects, boards or cards there are.
#
#   Overview.new(member).rows  # => [Overview::Row]
class Overview
  # How many in-progress cards a board shows before "and N more".
  CARDS_SHOWN = 5
  FILTERS = %w[ all pinned overdue active_agents on_hold ].freeze

  Row = Data.define(:project, :pinned, :boards, :open_todos, :overdue_todos, :held_todos) do
    def empty?
      boards.empty? && open_todos.zero?
    end

    def overdue?
      overdue_todos.positive? || boards.any? { |line| line.cards.any?(&:overdue?) }
    end

    def on_hold?
      held_todos.positive? || boards.any? { |line| line.cards.any? { |card_line| card_line.card.on_hold? } }
    end
  end

  BoardLine = Data.define(:board, :columns, :cards, :more)
  ColumnCount = Data.define(:column, :count, :stage)
  CardLine = Data.define(:card, :column, :next_step, :done, :total) do
    def overdue?
      card.due_on.present? && card.due_on < Date.current
    end
  end

  def initialize(member)
    @member = member
    @access = Access.new(member)
  end

  def rows(filter: "all")
    @all_rows ||= begin
      pinned = Pin.where(member: @member, project_id: project_ids).pluck(:project_id).to_set
      rows = projects.map do |project|
        Row.new(project, pinned.include?(project.id), board_lines(project), open_todos[project.id] || 0, overdue_todos[project.id] || 0,
          held_todos[project.id] || 0)
      end
      # Pinned first, empty projects last, by name within each.
      rows.each_with_index.sort_by { |row, index| [ row.pinned ? 0 : 1, row.empty? ? 1 : 0, index ] }.map(&:first)
    end

    case filter.to_s
    when "pinned" then @all_rows.select(&:pinned)
    when "overdue" then @all_rows.select(&:overdue?)
    when "active_agents"
      active_ids = active_work_requests.map(&:project_id).to_set
      @all_rows.select { |row| active_ids.include?(row.project.id) }
    when "on_hold" then @all_rows.select(&:on_hold?)
    else @all_rows
    end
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
    def projects
      @projects ||= @access.team_projects.active.by_name.to_a
    end

    def project_ids
      projects.map(&:id)
    end

    def boards
      @boards ||= Board.where(project_id: project_ids).by_name.to_a
    end

    def columns
      @columns ||= Column.where(board_id: boards.map(&:id)).ordered.to_a.group_by(&:board_id)
    end

    def card_counts
      @card_counts ||= Card.active.where(board_id: boards.map(&:id)).group(:column_id).count
    end

    def board_lines(project)
      boards.select { |board| board.project_id == project.id }.map { |board| board_line(board) }
    end

    def board_line(board)
      list = columns.fetch(board.id, [])
      last = list.map(&:position).max || 0
      counts = list.map { |column| ColumnCount.new(column, card_counts[column.id] || 0, Board::Stage.of(column.position, last)) }
      working = working_cards(board)
      BoardLine.new(board, counts, working.first(CARDS_SHOWN).map { |card| card_line(card) }, [ working.size - CARDS_SHOWN, 0 ].max)
    end

    # Active cards in every in-progress column, by column then place.
    def in_progress_cards
      @in_progress_cards ||= begin
        ids = columns.values.flat_map do |list|
          last = list.map(&:position).max
          list.select { |column| Board::Stage.of(column.position, last) == :in_progress }.map(&:id)
        end
        Card.active.where(column_id: ids).ordered.includes(:assignees).to_a.group_by(&:column_id)
      end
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

    # Steps of the cards shown, in order, with their assignees.
    def steps
      @steps ||= begin
        shown = boards.flat_map { |board| working_cards(board).first(CARDS_SHOWN) }
        Step.where(card_id: shown.map(&:id)).ordered.includes(:assignee).to_a.group_by(&:card_id)
      end
    end

    def open_todo_scope
      Todo.open.joins(:todo_list).where(todo_lists: { project_id: project_ids, archived_at: nil }).group("todo_lists.project_id")
    end

    def open_todos
      @open_todos ||= open_todo_scope.count
    end

    def held_todos
      @held_todos ||= open_todo_scope.where(on_hold: true).count
    end

    def overdue_todos
      @overdue_todos ||= open_todo_scope.where(due_on: ...Date.current).count
    end
end
