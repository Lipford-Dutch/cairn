# How a member wants to hear about each kind of notification (M10). No row
# means the defaults: push and email both on.
class CreateNotificationPreferences < ActiveRecord::Migration[8.1]
  def change
    create_table :notification_preferences do |t|
      t.references :member, null: false, foreign_key: true, index: false
      t.string :kind, null: false
      t.boolean :push, null: false, default: true
      t.boolean :email, null: false, default: true
      t.timestamps
    end
    add_index :notification_preferences, [ :member_id, :kind ], unique: true
  end
end
