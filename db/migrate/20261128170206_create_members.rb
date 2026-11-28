# A member is a person now; agents (M8) share the table, told apart by kind.
# Email and password are nullable because an agent will have neither.
class CreateMembers < ActiveRecord::Migration[8.1]
  def change
    create_table :members do |t|
      t.string :name, null: false
      t.string :kind, null: false, default: "person"
      t.boolean :owner, null: false, default: false
      t.string :email_address
      t.string :password_digest
      t.datetime :removed_at

      t.timestamps
    end
    add_index :members, :email_address, unique: true
    add_index :members, :kind
  end
end
