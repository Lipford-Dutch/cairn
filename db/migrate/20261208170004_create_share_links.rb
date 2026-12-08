# Public share links (v0.4): a read-only page for one card, note or message,
# reached by a secret token. Only the token's SHA-256 digest is stored.
class CreateShareLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :share_links do |t|
      t.references :project, null: false, foreign_key: true
      t.references :shareable, polymorphic: true, null: false
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :digest, null: false
      t.datetime :expires_at
      t.datetime :revoked_at

      t.timestamps
    end
    add_index :share_links, :digest, unique: true
  end
end
