# What is given to a member across every project they can see: cards, steps
# and to-dos, still to be done, grouped by project with overdue work first.
# The web page and the HTTP API's /api/assignments (M8) read this.
#
#   Assignments.new(member).groups  # => [Assignments::Group(project, items)]
#
# Still to be done means: a card that is not archived and not in its board's
# finishing column (Board::Stage), a step not ticked on a card not archived,
# a to-do not completed on a list not archived. Archived projects are left
# out, since nothing in them can be done. A fixed number of queries however
# many projects or items there are. On the same due date a card's priority
# (Card::Priority) orders it, urgent first; work with none sits with normal.
class Assignments
  Item = Data.define(:kind, :record, :project, :title, :due_on, :context) do
    def overdue?
      due_on.present? && due_on < Date.current
    end

    # A card's priority; steps and to-dos have none.
    def priority
      record.try(:priority)
    end

    # Overdue first (oldest first), then by due date, then undated; on the
    # same day (or among the undated) urgent work comes before low.
    def sort_key
      [ overdue? ? 0 : 1, due_on ? 0 : 1, due_on || Date.current, Card.priority_rank(priority), title.downcase ]
    end
  end

  Group = Data.define(:project, :items) do
    def overdue_count
      items.count(&:overdue?)
    end
  end

  def initialize(member)
    @member = member
    @access = Access.new(member)
  end

  def groups
    items.group_by(&:project).map { |project, list| Group.new(project, list.sort_by(&:sort_key)) }
      .sort_by { |group| [ -group.overdue_count, group.items.first.due_on ? 0 : 1, group.items.first.due_on || Date.current, group.project.name.downcase ] }
  end

  def items
    @items ||= (cards + steps + todos)
  end

  def empty?
    items.empty?
  end

  private
    def projects
      @access.team_projects.active.select(:id)
    end

    def cards
      list = Card.active.joins(:board, :card_assignments)
        .where(card_assignments: { member_id: @member.id }, boards: { project_id: projects })
        .includes(:column, board: :project).to_a
      last = Column.where(board_id: list.map(&:board_id).uniq).group(:board_id).maximum(:position)
      list.reject { |card| Board::Stage.of(card.column.position, last.fetch(card.board_id)) == :finished }
        .map { |card| Item.new(:card, card, card.project, card.title, card.due_on, "#{card.board.name} · #{card.column.name}") }
    end

    def steps
      Step.joins(card: :board).where(assignee_id: @member.id, completed_at: nil)
        .where(cards: { archived_at: nil, trashed_at: nil }, boards: { project_id: projects })
        .includes(card: { board: :project })
        .map { |step| Item.new(:step, step, step.project, step.title, step.due_on, "Step on #{step.card.title}") }
    end

    def todos
      Todo.open.joins(:todo_list, :assignments)
        .where(todo_assignments: { member_id: @member.id }, todo_lists: { archived_at: nil, project_id: projects })
        .includes(todo_list: :project)
        .map { |todo| Item.new(:todo, todo, todo.project, todo.title, todo.due_on, todo.todo_list.name) }
    end
end
