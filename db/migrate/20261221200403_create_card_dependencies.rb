class CreateCardDependencies < ActiveRecord::Migration[8.1]
  def change
    # One card (card_id) blocked by another (blocker_id) in the same project.
    create_table :card_dependencies do |t|
      t.references :card, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :blocker, null: false, foreign_key: { to_table: :cards, on_delete: :cascade }

      t.timestamps
    end

    add_index :card_dependencies, [ :card_id, :blocker_id ], unique: true
    add_check_constraint :card_dependencies, "card_id <> blocker_id", name: "card_dependencies_not_itself"
  end
end
