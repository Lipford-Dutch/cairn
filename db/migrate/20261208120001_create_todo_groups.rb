class CreateTodoGroups < ActiveRecord::Migration[8.1]
  def change
    create_table :todo_groups do |t|
      t.references :todo_list, null: false, foreign_key: true
      t.string :name, null: false
      t.integer :position

      t.timestamps
    end

    add_index :todo_groups, [ :todo_list_id, :position ], unique: true
  end
end
