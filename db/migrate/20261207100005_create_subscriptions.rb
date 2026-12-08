class CreateSubscriptions < ActiveRecord::Migration[8.1]
  def change
    create_table :subscriptions do |t|
      t.references :member, null: false, foreign_key: true
      t.string :subscribable_type, null: false
      t.integer :subscribable_id, null: false
      t.boolean :subscribed, null: false, default: true

      t.timestamps
    end

    add_index :subscriptions, [ :member_id, :subscribable_type, :subscribable_id ], unique: true, name: "index_subscriptions_uniqueness"
    add_index :subscriptions, [ :subscribable_type, :subscribable_id, :subscribed ], name: "index_subscriptions_on_subscribable_and_subscribed"
  end
end
