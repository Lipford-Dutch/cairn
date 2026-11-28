class CreateNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :notes do |t|
      t.references :project, null: false, foreign_key: true
      t.references :author, null: false, foreign_key: { to_table: :members }
      t.references :last_edited_by, foreign_key: { to_table: :members }
      t.string :title, null: false
      t.integer :position, null: false, default: 0
      t.datetime :published_at
      t.datetime :edited_at
      t.timestamps
    end
    add_index :notes, [ :project_id, :position ]
  end
end
