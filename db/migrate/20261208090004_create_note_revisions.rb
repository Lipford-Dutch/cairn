# Docs & Files (v0.3): a published note's earlier versions, kept whenever its
# title or body changes, so any one can be compared and restored.
class CreateNoteRevisions < ActiveRecord::Migration[8.1]
  def change
    create_table :note_revisions do |t|
      t.references :note, null: false, foreign_key: true
      t.references :editor, foreign_key: { to_table: :members }
      t.string :title, null: false
      t.text :body_html
      t.text :body_plain
      t.datetime :created_at, null: false
    end
    add_index :note_revisions, [ :note_id, :created_at ]
  end
end
