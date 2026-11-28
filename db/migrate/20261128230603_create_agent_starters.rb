class CreateAgentStarters < ActiveRecord::Migration[8.1]
  def change
    # Members an agent's owner allows, by name, to start the agent working.
    create_table :agent_starters do |t|
      t.references :agent, null: false, foreign_key: { to_table: :members }
      t.references :member, null: false, foreign_key: true

      t.timestamps
    end
    add_index :agent_starters, [ :agent_id, :member_id ], unique: true
  end
end
