# A plain list of to-dos in a project, for work that does not need a board.
# Lists are ordered by hand (see Positioned), can be renamed, and are archived
# rather than deleted. An archived list, or any list in an archived project, is
# read-only. Every change goes through a method here that takes by: and asks
# Access, and is announced to people viewing the project's lists once saved.
class TodoList < ApplicationRecord
  include Positioned, TodoList::Archiving
  include TodoList::AgentWork

  belongs_to :project
  belongs_to :created_by, class_name: "Member"
  belongs_to :milestone, optional: true
  has_many :todos, -> { order(:position, :id) }, dependent: :destroy, inverse_of: :todo_list
  has_many :todo_groups, -> { order(:position, :id) }, dependent: :destroy, inverse_of: :todo_list

  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, length: { maximum: 100 }
  validate :milestone_in_same_project

  # Whether a client may find its to-dos is kept in the search index.
  after_save { SearchEntry.refresh_dependents(self) if saved_change_to_visible_to_clients? }

  # The stream a page showing a project's lists listens on.
  def self.stream(project)
    [ project, :todo_lists ]
  end

  # Starts a list at the end of the project's lists. Returns the list, unsaved
  # with errors when the name is invalid.
  def self.start(project:, by:, name:, milestone_id: nil)
    Access.new(by).change!(project)
    list = new(project: project, created_by: by, name: name, milestone_id: milestone_id.presence)
    transaction do
      list.position = next_position(project_id: project.id)
      list.save
    end
    list.announce_change if list.persisted?
    list
  end

  def revise(by:, name: :keep, milestone_id: :keep)
    check_change!(by)
    attrs = {}
    attrs[:name] = name unless name == :keep
    attrs[:milestone_id] = milestone_id.presence unless milestone_id == :keep
    update(attrs).tap { |saved| announce_change if saved }
  end

  def rename(by:, name:)
    revise(by: by, name: name)
  end

  # Puts the list at a place (0 is first) among the project's active lists.
  def move_to(position, by:)
    check_change!(by)
    transaction do
      ids = TodoList.active.where(project_id: project_id).where.not(id: id).ordered.ids
      ids.insert(position.to_i.clamp(0, ids.size), id)
      TodoList.write_order(ids, project_id: project_id)
    end
    announce_change
    reload
  end

  # Adds a to-do at the bottom of the open ones, in a group of this list when
  # given. Returns it, unsaved with errors when invalid.
  def add_todo(by:, title:, notes: nil, due_on: nil, assignee_ids: nil, todo_group_id: nil, recurrence_rule: nil)
    check_change!(by)
    todo = todos.build(created_by: by, title: title, notes: notes, due_on: due_on, edited_by: by,
      todo_group_id: todo_group_id.presence, recurrence_rule: recurrence_rule.presence || "none")
    todo.assign_to(assignee_ids) unless assignee_ids.nil?
    transaction do
      todo.position = Todo.next_position(todo_list_id: id)
      todo.save
    end
    announce_change if todo.persisted?
    todo
  end

  def open_todos
    todos.reject { |todo| todo.trashed? || todo.completed? }
  end

  # Open to-dos in no group, then each group with its open to-dos, for the
  # page that shows the list.
  def open_todos_by_group
    open = open_todos
    [ open.select { |todo| todo.todo_group_id.nil? },
      todo_groups.map { |group| [ group, open.select { |todo| todo.todo_group_id == group.id } ] } ]
  end

  # Completed to-dos, the most recently completed first.
  def completed_todos
    todos.select { |todo| !todo.trashed? && todo.completed? }.sort_by { |todo| [ -todo.completed_at.to_f, todo.id ] }
  end

  def progress
    visible = todos.reject(&:trashed?)
    TodoList::Progress.new(done: visible.count(&:completed?), total: visible.size)
  end

  # May this member, through their access, change the list and its to-dos?
  def changeable?(access)
    !archived? && access.change?(self)
  end

  def check_change!(by)
    Access.new(by).change!(self)
    raise NotAllowed, "this list is archived" if archived?
  end

  # Tells everyone viewing the project's lists to refresh, after the current
  # transaction commits, so what they fetch is already saved. The broadcast
  # carries no content: each page fetches itself again as its own member.
  def announce_change
    stream = TodoList.stream(project)
    ActiveRecord.after_all_transactions_commit do
      Turbo::StreamsChannel.broadcast_refresh_to(*stream)
    end
  end

  private
    def milestone_in_same_project
      return if milestone_id.blank?
      return if milestone && milestone.project_id == project_id

      errors.add(:milestone, "must belong to this project")
    end
end
