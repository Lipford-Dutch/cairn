# Reordering a to-do among the open ones on its list, or moving it to another
# list in the same project. Positions are whole numbers from 0, renumbered on
# each move; a list is short enough for that to be cheap.
module Todo::Moving
  extend ActiveSupport::Concern

  # Puts the to-do at a place (0 is first) among the open to-dos of a list,
  # its own by default. Without a place it goes to the bottom.
  def move(by:, to: todo_list, position: nil)
    todo_list.check_change!(by)
    to.check_change!(by)
    raise NotAllowed, "a to-do moves only between lists in its project" unless to.project_id == todo_list.project_id

    transaction do
      ids = to.todos.open.where.not(id: id).reorder(:position, :id).ids
      ids.insert(position.nil? ? ids.size : position.to_i.clamp(0, ids.size), id)
      ids.each_with_index do |todo_id, index|
        Todo.where(id: todo_id).where.not(id: id).update_all(position: index)
      end
      update!(todo_list: to, position: ids.index(id))
    end
  end
end
