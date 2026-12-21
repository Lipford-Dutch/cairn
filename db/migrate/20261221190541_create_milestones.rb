class CreateMilestones < ActiveRecord::Migration[8.1]
  def change
    create_table :milestones do |t|
      t.references :project, null: false, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :name, null: false
      t.date :due_on

      t.timestamps
    end

    add_index :milestones, [ :project_id, :due_on, :id ]

    add_reference :cards, :milestone, null: true, foreign_key: { on_delete: :nullify }
    add_reference :todo_lists, :milestone, null: true, foreign_key: { on_delete: :nullify }
  end
end
