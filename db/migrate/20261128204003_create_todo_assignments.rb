class CreateTodoAssignments < ActiveRecord::Migration[8.1]
  def change
    create_table :todo_assignments do |t|
      t.references :todo, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true

      t.timestamps
    end
    add_index :todo_assignments, [ :todo_id, :member_id ], unique: true
  end
end
