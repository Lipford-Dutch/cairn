# Docs & Files (v0.3): a file uploaded straight to a project, not into an
# item's formatted text. Its bytes are an Active Storage attachment.
class CreateProjectFiles < ActiveRecord::Migration[8.1]
  def change
    create_table :project_files do |t|
      t.references :project, null: false, foreign_key: true
      t.references :folder, foreign_key: true
      t.references :uploaded_by, null: false, foreign_key: { to_table: :members }
      t.string :title, null: false
      t.text :description
      t.integer :position, null: false, default: 0

      t.timestamps
    end
    add_index :project_files, [ :project_id, :folder_id, :position ]
  end
end
