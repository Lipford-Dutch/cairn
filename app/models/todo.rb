# One thing to do on a to-do list: a title, formatted notes, assignees and a
# due date. Open to-dos are ordered by hand (see Positioned); completed ones
# give up their place and sit apart under the list. Its project is its list's,
# so Access needs nothing more.
class Todo < ApplicationRecord
  include DueDate
  include Positioned, Todo::Assigning, Todo::Completion, Todo::Moving, FormattedText, Commentable
  include Todo::Activity
  include Searchable
  include AgentWork
  include Subscribable
  include Recurring, Holdable
  include Backlinkable
  include Trashable

  belongs_to :todo_list
  belongs_to :todo_group, optional: true
  belongs_to :created_by, class_name: "Member"
  # Capped as a message's body is.
  has_formatted_text :notes, max: Writing::MAX_LENGTH

  delegate :project, :announce_change, to: :todo_list

  normalizes :title, with: ->(title) { title.squish }

  validates :title, presence: true, length: { maximum: 200 }
  validate :group_in_same_list

  # Every to-do in a project's lists, archived ones included.
  scope :in_project, ->(project) { joins(:todo_list).where(todo_lists: { project_id: project }) }

  REVISABLE = %i[ title notes due_on recurrence_rule on_hold on_hold_reason todo_group_id ].freeze

  # Changes any of title, notes, due date, assignees, repeat, hold and group.
  # Returns false with errors when invalid.
  def revise(by:, **attributes)
    todo_list.check_change!(by)
    raise NotAllowed, "that to-do is in the trash" if trashed?
    assignee_ids = attributes.delete(:assignee_ids)
    self.edited_by = by
    attributes[:todo_group_id] = attributes[:todo_group_id].presence if attributes.key?(:todo_group_id)
    assign_attributes(attributes.slice(*REVISABLE))
    assign_to(assignee_ids) unless assignee_ids.nil?
    save.tap { |saved| announce_change if saved }
  end

  # Comments follow the list: none on an archived one. A client comments on a
  # to-do on a list shown to clients (Access#comment_on?).
  def commenting_allowed?(access)
    !trashed? && !todo_list.archived? && access.comment_on?(todo_list)
  end

  def check_commenting!(by)
    raise NotAllowed, "you cannot comment on an item in the trash" if trashed?
    Access.new(by).comment_on?(todo_list) or raise NotAllowed, "you cannot comment on that"
    raise NotAllowed, "this list is archived" if todo_list.archived?
  end

  def overdue?
    due_on.present? && !completed? && due_on < Date.current
  end

  private
    def group_in_same_list
      errors.add(:todo_group, "must be in the same list") if todo_group_id && todo_group&.todo_list_id != todo_list_id
    end
end
