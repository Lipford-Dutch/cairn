# A plain list of to-dos in a project, for work that does not need a board.
# Lists are ordered by hand, can be renamed, and are archived rather than
# deleted. An archived list, or any list in an archived project, is read-only.
# Every change goes through a method here that takes by: and asks Access.
class TodoList < ApplicationRecord
  include TodoList::Archiving, TodoList::Ordering, TodoList::LiveUpdates

  belongs_to :project
  belongs_to :created_by, class_name: "Member"
  has_many :todos, -> { order(:position, :id) }, dependent: :destroy, inverse_of: :todo_list

  normalizes :name, with: ->(name) { name.squish }

  validates :name, presence: true, length: { maximum: 100 }

  # Starts a list at the end of the project's lists. Returns the list, unsaved
  # with errors when the name is invalid.
  def self.start(project:, by:, name:)
    Access.new(by).change!(project)
    list = new(project: project, created_by: by, name: name, position: next_position(project))
    list.save
    list
  end

  def rename(by:, name:)
    check_change!(by)
    update(name: name)
  end

  # Adds a to-do at the bottom of the open ones. Returns it, unsaved with
  # errors when invalid.
  def add_todo(by:, title:, notes: nil, due_on: nil, assignee_ids: nil)
    check_change!(by)
    todo = todos.build(created_by: by, title: title, notes: notes, due_on: due_on, position: next_todo_position)
    todo.assign_to(assignee_ids) unless assignee_ids.nil?
    todo.save
    todo
  end

  def open_todos
    todos.reject(&:completed?)
  end

  # Completed to-dos, the most recently completed first.
  def completed_todos
    todos.select(&:completed?).sort_by { |todo| [ -todo.completed_at.to_f, todo.id ] }
  end

  def progress
    TodoList::Progress.new(done: todos.count(&:completed?), total: todos.size)
  end

  # May this member, through their access, change the list and its to-dos?
  def changeable?(access)
    !archived? && access.change?(self)
  end

  def check_change!(by)
    access = Access.new(by)
    access.change!(self)
    raise NotAllowed, "this list is archived" if archived?
  end

  private
    def next_todo_position
      (todos.maximum(:position) || -1) + 1
    end
end
