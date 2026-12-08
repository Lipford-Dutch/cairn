class CreateColumnAutomations < ActiveRecord::Migration[8.1]
  def change
    create_table :column_automations do |t|
      t.references :column, null: false, foreign_key: true, index: { unique: true }
      t.references :auto_assign_agent, foreign_key: { to_table: :members }
      t.boolean :auto_enable_vote, null: false, default: false
      t.references :configured_by, null: false, foreign_key: { to_table: :members }
      t.timestamps
    end
  end
end
