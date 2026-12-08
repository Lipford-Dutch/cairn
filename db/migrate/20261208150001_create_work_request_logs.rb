class CreateWorkRequestLogs < ActiveRecord::Migration[8.1]
  def change
    create_table :work_request_logs do |t|
      t.references :work_request, null: false, foreign_key: true
      t.string :kind, null: false, default: "info"
      t.string :message, null: false
      t.datetime :created_at, null: false
    end

    add_index :work_request_logs, [ :work_request_id, :id ]
  end
end
