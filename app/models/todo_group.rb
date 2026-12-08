# A named group of to-dos inside one list ("Kitchen", "Upstairs"). Groups are
# ordered by hand (see Positioned). The list's to-dos keep one order across
# the list; a group shows its own in that order. Deleting a group keeps its
# to-dos: they move to the end of the list's ungrouped ones. Every change goes
# through a method that takes by: and asks the list (and so Access).
class TodoGroup < ApplicationRecord
  include Positioned

  belongs_to :todo_list
  has_many :todos, -> { order(:position, :id) }, inverse_of: :todo_group, dependent: nil

  delegate :project, :announce_change, to: :todo_list

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, length: { maximum: 100 }

  # Starts a group at the end of the list's groups. Returns it, unsaved with
  # errors when the name is invalid.
  def self.start(todo_list:, by:, name:)
    todo_list.check_change!(by)
    group = new(todo_list: todo_list, name: name)
    transaction do
      group.position = next_position(todo_list_id: todo_list.id)
      group.save
    end
    todo_list.announce_change if group.persisted?
    group
  end

  def rename(by:, name:)
    todo_list.check_change!(by)
    update(name: name).tap { |saved| announce_change if saved }
  end

  # Puts the group at a place (0 is first) among the list's groups.
  def move_to(position, by:)
    todo_list.check_change!(by)
    transaction do
      ids = TodoGroup.where(todo_list_id: todo_list_id).where.not(id: id).ordered.ids
      ids.insert(position.to_i.clamp(0, ids.size), id)
      TodoGroup.write_order(ids, todo_list_id: todo_list_id)
    end
    announce_change
    reload
  end

  # Deletes the group; its open to-dos go to the end of the ungrouped ones,
  # in the order they had, and its completed ones become ungrouped.
  def remove(by:)
    todo_list.check_change!(by)
    transaction do
      open = Todo.open.where(todo_list_id: todo_list_id)
      ungrouped = open.where(todo_group_id: nil).ordered.ids
      mine = open.where(todo_group_id: id).ordered.ids
      rest = open.where.not(todo_group_id: [ nil, id ]).ordered.ids
      Todo.where(todo_group_id: id).update_all(todo_group_id: nil, updated_at: Time.current)
      Todo.write_order(ungrouped + mine + rest, todo_list_id: todo_list_id)
      destroy!
      TodoGroup.write_order(TodoGroup.where(todo_list_id: todo_list_id).ordered.ids, todo_list_id: todo_list_id)
    end
    announce_change
  end
end
