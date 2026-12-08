class CreateReactions < ActiveRecord::Migration[8.1]
  def change
    create_table :reactions do |t|
      t.references :project, null: false, foreign_key: true
      t.string :reactable_type, null: false
      t.integer :reactable_id, null: false
      t.references :member, null: false, foreign_key: true
      t.string :emoji, null: false

      t.timestamps
    end

    add_index :reactions, [ :reactable_type, :reactable_id, :member_id, :emoji ], unique: true, name: "index_reactions_uniqueness"
    add_index :reactions, [ :reactable_type, :reactable_id ], name: "index_reactions_on_reactable"
  end
end
