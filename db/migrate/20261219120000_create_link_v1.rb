# Link v1 (docs/LINK.md): this install's identity, pairing codes, connections
# to other apps with their per-direction credentials, the outbox of events
# each connection may read, the events received from peers, idempotency keys
# for commands peers send, and links from Cairn projects and cards to records
# in another app.
class CreateLinkV1 < ActiveRecord::Migration[8.1]
  def change
    create_table :link_identities do |t|
      t.string :instance_id, null: false
      t.timestamps
      t.index :instance_id, unique: true
    end

    create_table :link_pairing_codes do |t|
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :code_digest, null: false
      t.text :scopes
      t.text :allowed_template_ids
      t.boolean :allow_private, null: false, default: false
      t.integer :failed_attempts, null: false, default: 0
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.datetime :voided_at
      t.timestamps
      t.index :code_digest, unique: true
    end

    create_table :link_connections do |t|
      t.string :public_id, null: false
      t.references :created_by, null: false, foreign_key: { to_table: :members }
      t.string :role, null: false # issuer or initiator: who minted the code
      t.string :local_origin, null: false # this install's origin, as told to the peer
      t.string :peer_app, null: false
      t.string :peer_version, null: false
      t.string :peer_instance_id, null: false
      t.string :peer_origin, null: false
      t.string :peer_server_origin
      t.boolean :peer_receives_push, null: false, default: true
      t.string :status, null: false, default: "active"
      t.string :status_reason
      t.datetime :paused_at
      t.datetime :revoked_at
      t.text :scopes_granted_to_peer
      t.text :scopes_granted_by_peer
      t.text :allowed_template_ids
      t.boolean :allow_private, null: false, default: false
      # Issued by Cairn for the peer -> Cairn direction: the token as a digest,
      # the signing secret encrypted (Cairn verifies with it).
      t.string :incoming_token_digest
      t.text :incoming_signing_secret_ciphertext
      # Issued by the peer for the Cairn -> peer direction, both encrypted.
      t.text :outgoing_token_ciphertext
      t.text :outgoing_signing_secret_ciphertext
      t.string :last_error
      t.datetime :last_delivered_at
      t.integer :dead_deliveries, null: false, default: 0
      t.timestamps
      t.index :public_id, unique: true
      t.index :incoming_token_digest, unique: true
      t.index :peer_instance_id
    end

    create_table :link_events do |t|
      t.references :link_connection, null: false, foreign_key: { on_delete: :cascade }
      t.string :event_id, null: false
      t.string :event_type, null: false
      t.text :body, null: false
      t.datetime :occurred_at, null: false
      t.string :delivery_state, null: false, default: "pending" # pending, delivered, dead, skipped
      t.integer :attempts, null: false, default: 0
      t.string :last_error
      t.datetime :delivered_at
      t.timestamps
      t.index [ :link_connection_id, :event_id ], unique: true
      t.index :created_at
    end

    create_table :link_received_events do |t|
      t.references :link_connection, null: false, foreign_key: { on_delete: :cascade }
      t.string :event_id, null: false
      t.string :event_type, null: false
      t.text :body, null: false
      t.datetime :processed_at
      t.timestamps
      t.index [ :link_connection_id, :event_id ], unique: true
    end

    create_table :link_idempotency_keys do |t|
      t.references :link_connection, null: false, foreign_key: { on_delete: :cascade }
      t.string :key, null: false
      t.string :fingerprint, null: false
      t.integer :status
      t.text :body
      t.timestamps
      t.index [ :link_connection_id, :key ], unique: true
      t.index :created_at
    end

    create_table :link_external_links do |t|
      t.references :link_connection, null: false, foreign_key: { on_delete: :cascade }
      t.references :project, null: false, foreign_key: { on_delete: :cascade }
      t.references :card, foreign_key: { on_delete: :cascade }
      t.string :remote_app, null: false
      t.string :remote_type, null: false
      t.string :remote_id, null: false
      t.string :remote_url, null: false
      t.string :title
      t.string :subtitle
      t.string :status
      t.boolean :visible_to_clients, null: false, default: false
      t.datetime :preview_fetched_at
      t.boolean :preview_missing, null: false, default: false
      t.timestamps
      t.index [ :link_connection_id, :project_id, :card_id, :remote_type, :remote_id ], unique: true, name: "index_link_external_links_uniqueness"
    end
  end
end
