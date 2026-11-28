# The order of a project's active lists, kept as whole-number positions from
# 0. Moving a list renumbers its siblings; a project has few lists.
module TodoList::Ordering
  extend ActiveSupport::Concern

  included do
    scope :ordered, -> { order(:position, :id) }
  end

  class_methods do
    def next_position(project)
      (where(project: project).active.maximum(:position) || -1) + 1
    end
  end

  # Puts the list at a place (0 is first) among the project's active lists.
  def move_to(position, by:)
    check_change!(by)
    transaction do
      ids = self.class.where(project: project).active.ordered.where.not(id: id).ids
      ids.insert(position.to_i.clamp(0, ids.size), id)
      ids.each_with_index do |list_id, index|
        self.class.where(id: list_id).where.not(id: id).update_all(position: index)
      end
      update!(position: ids.index(id))
    end
  end
end
