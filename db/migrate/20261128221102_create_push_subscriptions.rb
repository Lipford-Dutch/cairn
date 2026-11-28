# A browser that turned push on (M10): its push service endpoint and keys,
# for one member's signed-in session. Ending the session removes it.
class CreatePushSubscriptions < ActiveRecord::Migration[8.1]
  def change
    create_table :push_subscriptions do |t|
      t.references :member, null: false, foreign_key: true
      t.references :session, foreign_key: { on_delete: :cascade }
      t.string :endpoint, null: false, index: { unique: true }
      t.string :p256dh, null: false
      t.string :auth, null: false
      t.string :device_name, null: false
      t.datetime :last_sent_at
      t.timestamps
    end
  end
end
