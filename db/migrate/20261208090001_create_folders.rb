# Docs & Files (v0.3): folders nest inside a project's Docs & Files, and a
# note may sit in one.
class CreateFolders < ActiveRecord::Migration[8.1]
  def change
    create_table :folders do |t|
      t.references :project, null: false, foreign_key: true
      t.references :parent, foreign_key: { to_table: :folders }
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :name, null: false
      t.integer :position, null: false, default: 0

      t.timestamps
    end
    add_index :folders, [ :project_id, :parent_id, :position ]

    add_reference :notes, :folder, foreign_key: true
  end
end
