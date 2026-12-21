# What is given to a member across every project they can see: cards, steps
# and to-dos, still to be done, grouped by project or by due date with overdue
# work first. The web page and the HTTP API's /api/assignments (M8) read this.
#
#   Assignments.new(member).groups                         # => [Assignments::Group(project, items)]
#   Assignments.new(member).due_groups                     # => [Assignments::DueGroup(key, label, items)]
#   Assignments.new(teammate, viewer: member).due_groups   # scoped to projects both can see as team members
#
# Still to be done means: a card that is not archived and not in its board's
# finishing column (Board::Stage), a step not ticked on a card not archived,
# a to-do not completed on a list not archived. Archived projects are left
# out, since nothing in them can be done. A fixed number of queries however
# many projects or items there are. On the same due date a card's priority
# (Card::Priority) orders it, urgent first; work with none sits with normal.
class Assignments
  DUE_BUCKETS = [
    [ :overdue, "Overdue" ],
    [ :today, "Today" ],
    [ :this_week, "This week" ],
    [ :later, "Later" ],
    [ :undated, "No due date" ]
  ].freeze

  Item = Data.define(:kind, :record, :project, :title, :due_on, :context) do
    def overdue?
      due_on.present? && due_on < Date.current
    end

    def due_bucket(today = Date.current)
      return :undated if due_on.nil?
      return :overdue if due_on < today
      return :today if due_on == today
      return :this_week if due_on <= today + 6.days

      :later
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

  DueGroup = Data.define(:key, :label, :items)

  # Active teammates (people and agents) who share at least one active team
  # project with viewer, so Mine can filter to a teammate's cross-project
  # workload without leaking projects viewer cannot see.
  def self.teammates_for(viewer)
    shared_projects = Access.new(viewer).team_projects.active
    return [] unless shared_projects.exists?

    member_ids = Membership.team.where(project_id: shared_projects.select(:id)).select(:member_id)
    base = Member.active.where.not(id: viewer.id)
    base.where(id: member_ids).or(base.where(owner: true)).includes(:owned_by).by_name.to_a
  end

  def initialize(member, viewer: member)
    @member = member
    @viewer = viewer
    @access = Access.new(member)
    @viewer_access = viewer == member ? @access : Access.new(viewer)
  end

  def groups
    items.group_by(&:project).map { |project, list| Group.new(project, list.sort_by(&:sort_key)) }
      .sort_by { |group| [ -group.overdue_count, group.items.first.due_on ? 0 : 1, group.items.first.due_on || Date.current, group.project.name.downcase ] }
  end

  def due_groups(today: Date.current)
    grouped = items.group_by { |item| item.due_bucket(today) }
    DUE_BUCKETS.filter_map do |key, label|
      list = grouped[key]
      next if list.blank?

      DueGroup.new(key, label, list.sort_by(&:sort_key))
    end
  end

  def items
    @items ||= (cards + steps + todos)
  end

  def empty?
    items.empty?
  end

  private
    def projects
      scope = @access.team_projects.active
      scope = scope.where(id: @viewer_access.team_projects.active.select(:id)) if @viewer != @member
      scope.select(:id)
    end

    def cards
      list = Card.active.joins(:board, :card_assignments)
        .where(card_assignments: { member_id: @member.id }, boards: { project_id: projects, archived_at: nil })
        .includes(:column, board: :project).to_a
      columns_by_board = Column.where(board_id: list.map(&:board_id).uniq).ordered.to_a.group_by(&:board_id)
      list.reject do |card|
        board_columns = columns_by_board.fetch(card.board_id, [])
        finishing = card.board.finishing_column(board_columns)
        Board::Stage.for(card.column, columns: board_columns, finishing_column: finishing) == :finished
      end.map { |card| Item.new(:card, card, card.project, card.title, card.due_on, "#{card.board.name} · #{card.column.name}") }
    end

    def steps
      Step.joins(card: :board).where(assignee_id: @member.id, completed_at: nil)
        .where(cards: { archived_at: nil, trashed_at: nil }, boards: { project_id: projects, archived_at: nil })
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
