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

    # Not add_reference with a foreign key: on SQLite that makes the table
    # again, and dropping the old one deletes the rows elsewhere that go when
    # a card does (link_external_links).
    %i[ cards todo_lists ].each do |table|
      reversible do |dir|
        dir.up { execute "ALTER TABLE #{table} ADD COLUMN milestone_id integer REFERENCES milestones (id) ON DELETE SET NULL" }
        dir.down { remove_reference table, :milestone, foreign_key: true }
      end
      add_index table, :milestone_id
    end
  end
end
