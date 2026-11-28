# An archived list leaves the project's lists and is read-only until restored.
# Only someone who may change the project archives or restores a list.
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
    update!(archived_at: Time.current)
  end

  def restore!(by:)
    Access.new(by).change!(self)
    raise NotAllowed, "this list is not archived" unless archived?

    update!(archived_at: nil, position: self.class.next_position(project))
  end
end
