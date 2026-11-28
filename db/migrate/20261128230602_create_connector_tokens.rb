class CreateConnectorTokens < ActiveRecord::Migration[8.1]
  def change
    # A person's connector token. Only a SHA-256 digest is kept; the token is
    # shown once. last_used_at is when its connector last checked in.
    create_table :connector_tokens do |t|
      t.references :member, null: false, foreign_key: true
      t.string :name, null: false
      t.string :digest, null: false
      t.datetime :last_used_at
      t.datetime :revoked_at

      t.timestamps
    end
    add_index :connector_tokens, :digest, unique: true
  end
end
