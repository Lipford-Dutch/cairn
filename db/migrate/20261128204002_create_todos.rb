class CreateTodos < ActiveRecord::Migration[8.1]
  def change
    create_table :todos do |t|
      t.references :todo_list, null: false, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :title, null: false
      t.integer :position # nil once completed; see Positioned
      t.date :due_on
      t.datetime :completed_at
      t.references :completed_by, foreign_key: { to_table: :members }

      t.timestamps
    end
    add_index :todos, [ :todo_list_id, :position ], unique: true
  end
end
