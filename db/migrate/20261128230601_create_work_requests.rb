class CreateWorkRequests < ActiveRecord::Migration[8.1]
  def change
    # An item (card or to-do) assigned to an agent, queued for its owner's
    # connector. title, description and path are what is sent, as they were
    # when it was asked for.
    create_table :work_requests do |t|
      t.references :agent, null: false, foreign_key: { to_table: :members }
      t.references :requested_by, null: false, foreign_key: { to_table: :members }
      t.references :project, null: false, foreign_key: true
      t.references :item, polymorphic: true, null: false
      t.string :status, null: false, default: "queued"
      t.string :title, null: false
      t.text :description, null: false, default: ""
      t.string :path, null: false
      t.integer :handouts, null: false, default: 0
      t.datetime :handed_out_at
      # Changes with each hand-out; the connector holding it sends it back.
      t.string :claim
      t.datetime :started_at
      t.datetime :ended_at
      t.integer :exit_status
      # Why it failed or was cancelled, in words.
      t.string :reason
      t.references :cancelled_by, foreign_key: { to_table: :members }

      t.timestamps
    end
    add_index :work_requests, [ :status, :agent_id, :id ]
  end
end
