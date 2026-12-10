class CreateWebhookDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :webhook_deliveries do |t|
      t.references :webhook, null: false, foreign_key: true
      t.string :event, null: false
      t.string :delivery_id, null: false
      t.integer :status_code
      t.string :error
      t.text :response_snippet
      t.integer :attempt, null: false, default: 1
      t.text :payload_json
      t.datetime :delivered_at, null: false

      t.timestamps
    end

    add_index :webhook_deliveries, [ :webhook_id, :delivered_at ]
    add_index :webhook_deliveries, :delivery_id
  end
end
