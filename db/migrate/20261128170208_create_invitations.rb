class CreateInvitations < ActiveRecord::Migration[8.1]
  def change
    create_table :invitations do |t|
      t.string :token, null: false
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.references :used_by, foreign_key: { to_table: :members }
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.datetime :revoked_at

      t.timestamps
    end
    add_index :invitations, :token, unique: true
  end
end
