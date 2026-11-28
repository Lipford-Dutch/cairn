class CreateTodoLists < ActiveRecord::Migration[8.1]
  def change
    create_table :todo_lists do |t|
      t.references :project, null: false, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :name, null: false
      t.integer :position # nil while archived; see Positioned
      t.datetime :archived_at

      t.timestamps
    end
    add_index :todo_lists, [ :project_id, :position ], unique: true
  end
end
