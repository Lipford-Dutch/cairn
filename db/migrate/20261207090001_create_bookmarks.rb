# A member's own shortlist of things to come back to (v0.2): any project,
# board, card, to-do list, to-do, message or note they can see.
class CreateBookmarks < ActiveRecord::Migration[8.1]
  def change
    create_table :bookmarks do |t|
      t.references :member, null: false, foreign_key: true, index: false
      t.string :bookmarkable_type, null: false
      t.integer :bookmarkable_id, null: false
      t.timestamps
    end
    add_index :bookmarks, %i[ member_id bookmarkable_type bookmarkable_id ], unique: true, name: "index_bookmarks_uniqueness"
    add_index :bookmarks, %i[ bookmarkable_type bookmarkable_id ]
  end
end
