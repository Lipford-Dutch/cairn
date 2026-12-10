# One table for every token that acts on the API (v0.5): an agent's
# (cairn_...) and a person's own (cairnp_...). Existing agent tokens keep
# their digest and so keep working.
class UnifyAccessTokens < ActiveRecord::Migration[8.1]
  def change
    rename_table :agent_tokens, :access_tokens
    rename_column :access_tokens, :agent_id, :member_id
    add_column :access_tokens, :name, :string, null: false, default: ""
    # Which of write, manage and start_agents a person's token has; unused on
    # an agent's, which is read-only or not.
    add_column :access_tokens, :scopes, :string, null: false, default: ""

    add_column :members, :create_project, :boolean, null: false, default: false

    add_reference :events, :token, foreign_key: { to_table: :access_tokens, on_delete: :nullify }

    create_table :idempotency_keys do |t|
      t.references :access_token, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :key, null: false
      t.string :fingerprint, null: false
      t.integer :status
      t.text :body
      t.timestamps
      t.index [ :access_token_id, :key ], unique: true
      t.index :created_at
    end
  end
end
