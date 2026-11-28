# One thing a member is told (M10): what happened, by whom, and where to
# open it. Email waits on email_pending until a batch sends it.
class CreateNotifications < ActiveRecord::Migration[8.1]
  def change
    create_table :notifications do |t|
      t.references :member, null: false, foreign_key: true, index: false
      t.references :actor, foreign_key: { to_table: :members }
      t.string :kind, null: false
      t.string :title, null: false
      t.string :body, null: false
      t.string :path, null: false
      t.boolean :email_pending, null: false, default: false
      t.datetime :emailed_at
      t.datetime :created_at, null: false
    end
    add_index :notifications, [ :member_id, :email_pending ]
    add_index :notifications, [ :member_id, :id ]
  end
end
