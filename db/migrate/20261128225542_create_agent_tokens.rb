class CreateAgentTokens < ActiveRecord::Migration[8.1]
  def change
    # Only a SHA-256 digest of each token is kept; the token itself is shown once.
    create_table :agent_tokens do |t|
      t.references :agent, null: false, foreign_key: { to_table: :members }
      t.string :digest, null: false
      t.boolean :read_only, null: false, default: false
      t.datetime :last_used_at
      t.datetime :revoked_at

      t.timestamps
    end
    add_index :agent_tokens, :digest, unique: true
  end
end
