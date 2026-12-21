# Reordering a to-do among the open ones on its list, or moving it to another
# list in the same project, and into or out of a group. Both lists' orders are
# rewritten in one transaction (see Positioned). A list keeps one order for all
# its open to-dos; a place given with a group counts within that group. A
# completed to-do has no place, so it just changes list. Moving between
# projects is Todo::Transfer.
module Todo::Moving
  extend ActiveSupport::Concern

  # Puts the to-do at a place (0 is first) among the open to-dos of a list,
  # its own by default, and of a group of it (nil for none). Without a place
  # it goes to the bottom. Without group: it keeps its group on its own list
  # and has none on another.
  def move(by:, to: todo_list, position: nil, group: :keep)
    from = todo_list
    from.check_change!(by)
    to.check_change!(by)
    raise NotAllowed, "a to-do moves only between lists in its project" unless to.project_id == from.project_id

    group = (to == from ? todo_group : nil) if group == :keep
    raise NotAllowed, "that group is on another list" if group && group.todo_list_id != to.id

    transaction do
      lock!
      raise ArgumentError, "a to-do in the trash cannot be moved" if trashed?

      if completed?
        update!(todo_list: to, todo_group: group)
      else
        others = Todo.open.where(todo_list_id: to.id).where.not(id: id).ordered.pluck(:id, :todo_group_id)
        ids = others.map(&:first)
        ids.insert(place_among(others, group&.id, position), id)
        Todo.write_order(ids, todo_list_id: to.id)
        Todo.write_order(Todo.open.where(todo_list_id: from.id).ordered.ids, todo_list_id: from.id) unless from == to
        update_columns(todo_group_id: group&.id, updated_at: Time.current)
      end
    end
    to.announce_change
    from.announce_change unless from == to
    reload
  end

  private
    # Where in the whole list's order the to-do goes, to sit at position
    # among the others in the same group (nil, ungrouped).
    def place_among(others, group_id, position)
      ids = others.map(&:first)
      peers = others.select { |_, other_group| other_group == group_id }.map(&:first)
      return ids.size if peers.empty?
      return ids.index(peers.last) + 1 if position.nil? || position.to_i >= peers.size

      ids.index(peers[position.to_i.clamp(0, peers.size - 1)])
    end
end
