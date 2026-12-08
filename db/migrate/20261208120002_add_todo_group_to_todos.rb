class AddTodoGroupToTodos < ActiveRecord::Migration[8.1]
  def change
    add_reference :todos, :todo_group, null: true, foreign_key: true
  end
end
