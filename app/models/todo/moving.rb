# Reordering a to-do among the open ones on its list, or moving it to another
# list in the same project. Both lists' orders are rewritten in one transaction
# (see Positioned). A completed to-do has no place, so it just changes list.
module Todo::Moving
  extend ActiveSupport::Concern

  # Puts the to-do at a place (0 is first) among the open to-dos of a list,
  # its own by default. Without a place it goes to the bottom.
  def move(by:, to: todo_list, position: nil)
    from = todo_list
    from.check_change!(by)
    to.check_change!(by)
    raise NotAllowed, "a to-do moves only between lists in its project" unless to.project_id == from.project_id

    transaction do
      if completed?
        update!(todo_list: to)
      else
        ids = Todo.open.where(todo_list_id: to.id).where.not(id: id).ordered.ids
        ids.insert(position.nil? ? ids.size : position.to_i.clamp(0, ids.size), id)
        Todo.write_order(ids, todo_list_id: to.id)
        Todo.write_order(Todo.open.where(todo_list_id: from.id).ordered.ids, todo_list_id: from.id) unless from == to
        touch
      end
    end
    to.announce_change
    reload
  end
end
