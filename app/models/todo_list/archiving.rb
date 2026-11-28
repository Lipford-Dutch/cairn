# An archived list leaves the project's lists and is read-only until restored.
# It gives up its place (position nil, see Positioned); restoring puts it last.
module TodoList::Archiving
  extend ActiveSupport::Concern

  included do
    scope :active, -> { where(archived_at: nil) }
    scope :archived, -> { where.not(archived_at: nil) }
  end

  def archived?
    archived_at.present?
  end

  def archive!(by:)
    check_change!(by)
    transaction do
      update!(archived_at: Time.current, position: nil)
      TodoList.write_order(TodoList.active.where(project_id: project_id).ordered.ids, project_id: project_id)
    end
    announce_change
  end

  def restore!(by:)
    Access.new(by).change!(self)
    raise NotAllowed, "this list is not archived" unless archived?

    transaction do
      update!(archived_at: nil, position: TodoList.next_position(project_id: project_id))
    end
    announce_change
  end
end
