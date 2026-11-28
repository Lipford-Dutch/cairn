class CreateProjects < ActiveRecord::Migration[8.1]
  def change
    create_table :projects do |t|
      t.string :name, null: false
      t.text :description
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.datetime :archived_at

      t.timestamps
    end
    add_index :projects, :archived_at
  end
end
