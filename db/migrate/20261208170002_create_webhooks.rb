# Outbound webhooks (v0.4): a project tells another app (techat, datum, onq and
# the like) what happened, as signed JSON. The secret signs every delivery, so
# it is kept to sign with and shown to the team once when made or rotated.
class CreateWebhooks < ActiveRecord::Migration[8.1]
  def change
    create_table :webhooks do |t|
      t.references :project, null: false, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :url, null: false
      t.string :secret, null: false
      t.text :events, null: false, default: "[]"
      t.boolean :active, null: false, default: true
      t.integer :last_status_code
      t.datetime :last_delivered_at
      t.string :last_error

      t.timestamps
    end
  end
end
