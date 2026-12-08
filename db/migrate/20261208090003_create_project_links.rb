# Docs & Files (v0.3): a link to a page elsewhere, kept with a project's docs.
class CreateProjectLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :project_links do |t|
      t.references :project, null: false, foreign_key: true
      t.references :folder, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :title, null: false
      t.string :url, null: false
      t.text :description
      t.integer :position, null: false, default: 0

      t.timestamps
    end
    add_index :project_links, [ :project_id, :folder_id, :position ]
  end
end
