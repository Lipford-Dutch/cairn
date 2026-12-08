# Folders that group projects on the projects page. Deleting a folder takes
# its projects out of it and deletes none of them.
class CreateProjectFolders < ActiveRecord::Migration[8.1]
  def change
    create_table :project_folders do |t|
      t.string :name, null: false, limit: 80
      t.integer :position, null: false, default: 0
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.timestamps
    end

    add_reference :projects, :project_folder, null: true, foreign_key: { on_delete: :nullify }
  end
end
