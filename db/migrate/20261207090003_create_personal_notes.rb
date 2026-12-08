# A member's private scratchpad (v0.2): plain-text notes no one else sees,
# which can be promoted into a project's note or card.
class CreatePersonalNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :personal_notes do |t|
      t.references :member, null: false, foreign_key: true
      t.string :title, null: false
      t.text :body
      t.boolean :pinned, null: false, default: false
      t.timestamps
    end
    add_index :personal_notes, %i[ member_id pinned updated_at ]
  end
end
