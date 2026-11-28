class CreateMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :messages do |t|
      t.references :project, null: false, foreign_key: true
      t.references :author, null: false, foreign_key: { to_table: :members }
      t.references :last_edited_by, foreign_key: { to_table: :members }
      t.string :title, null: false
      t.datetime :published_at
      t.datetime :edited_at
      t.datetime :pinned_at
      t.timestamps
    end
    add_index :messages, [ :project_id, :published_at ]
  end
end
