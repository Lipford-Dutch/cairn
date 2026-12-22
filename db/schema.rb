# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_22_110000) do
  create_table "access_tokens", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "digest", null: false
    t.boolean "read_only", default: false, null: false
    t.datetime "last_used_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name", default: "", null: false
    t.string "scopes", default: "", null: false
    t.index ["digest"], name: "index_access_tokens_on_digest", unique: true
    t.index ["member_id"], name: "index_access_tokens_on_member_id"
  end

  create_table "action_text_rich_texts", force: :cascade do |t|
    t.string "name", null: false
    t.text "body"
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "agent_starters", force: :cascade do |t|
    t.integer "agent_id", null: false
    t.integer "member_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["agent_id", "member_id"], name: "index_agent_starters_on_agent_id_and_member_id", unique: true
    t.index ["agent_id"], name: "index_agent_starters_on_agent_id"
    t.index ["member_id"], name: "index_agent_starters_on_member_id"
  end

  create_table "ballots", force: :cascade do |t|
    t.integer "vote_id", null: false
    t.integer "member_id", null: false
    t.string "choice", null: false
    t.string "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_ballots_on_member_id"
    t.index ["vote_id", "member_id"], name: "index_ballots_on_vote_id_and_member_id", unique: true
    t.index ["vote_id"], name: "index_ballots_on_vote_id"
  end

  create_table "boards", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "created_by_id", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "finishing_column_id"
    t.datetime "archived_at"
    t.index ["archived_at"], name: "index_boards_on_archived_at"
    t.index ["created_by_id"], name: "index_boards_on_created_by_id"
    t.index ["finishing_column_id"], name: "index_boards_on_finishing_column_id"
    t.index ["project_id"], name: "index_boards_on_project_id"
  end

  create_table "bookmarks", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "bookmarkable_type", null: false
    t.integer "bookmarkable_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bookmarkable_type", "bookmarkable_id"], name: "index_bookmarks_on_bookmarkable_type_and_bookmarkable_id"
    t.index ["member_id", "bookmarkable_type", "bookmarkable_id"], name: "index_bookmarks_uniqueness", unique: true
  end

  create_table "calendar_event_attendees", force: :cascade do |t|
    t.integer "calendar_event_id", null: false
    t.integer "member_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["calendar_event_id", "member_id"], name: "idx_on_calendar_event_id_member_id_40433d516c", unique: true
    t.index ["calendar_event_id"], name: "index_calendar_event_attendees_on_calendar_event_id"
    t.index ["member_id"], name: "index_calendar_event_attendees_on_member_id"
  end

  create_table "calendar_events", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "created_by_id", null: false
    t.string "title", null: false
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.boolean "all_day", default: false, null: false
    t.string "location"
    t.string "url"
    t.string "recurrence_rule", default: "none", null: false
    t.date "recurrence_until"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_calendar_events_on_created_by_id"
    t.index ["project_id", "starts_at"], name: "index_calendar_events_on_project_id_and_starts_at"
    t.index ["project_id"], name: "index_calendar_events_on_project_id"
    t.index ["starts_at", "ends_at"], name: "index_calendar_events_on_starts_at_and_ends_at"
  end

  create_table "calendar_feeds", force: :cascade do |t|
    t.integer "member_id", null: false
    t.integer "project_id"
    t.string "digest", null: false
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["digest"], name: "index_calendar_feeds_on_digest", unique: true
    t.index ["member_id", "project_id", "revoked_at"], name: "idx_on_member_id_project_id_revoked_at_ae8b9d52e4"
    t.index ["member_id"], name: "index_calendar_feeds_on_member_id"
    t.index ["project_id"], name: "index_calendar_feeds_on_project_id"
  end

  create_table "card_assignments", force: :cascade do |t|
    t.integer "card_id", null: false
    t.integer "member_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["card_id", "member_id"], name: "index_card_assignments_on_card_id_and_member_id", unique: true
    t.index ["card_id"], name: "index_card_assignments_on_card_id"
    t.index ["member_id"], name: "index_card_assignments_on_member_id"
  end

  create_table "card_dependencies", force: :cascade do |t|
    t.integer "card_id", null: false
    t.integer "blocker_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blocker_id"], name: "index_card_dependencies_on_blocker_id"
    t.index ["card_id", "blocker_id"], name: "index_card_dependencies_on_card_id_and_blocker_id", unique: true
    t.check_constraint "card_id <> blocker_id", name: "card_dependencies_not_itself"
  end

  create_table "card_labels", force: :cascade do |t|
    t.integer "card_id", null: false
    t.integer "label_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["card_id", "label_id"], name: "index_card_labels_on_card_id_and_label_id", unique: true
    t.index ["card_id"], name: "index_card_labels_on_card_id"
    t.index ["label_id"], name: "index_card_labels_on_label_id"
  end

  create_table "cards", force: :cascade do |t|
    t.integer "board_id", null: false
    t.integer "column_id", null: false
    t.integer "created_by_id", null: false
    t.string "title", null: false
    t.date "due_on"
    t.integer "position"
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "recurrence_rule", default: "none", null: false
    t.boolean "on_hold", default: false, null: false
    t.string "on_hold_reason"
    t.boolean "visible_to_clients", default: false, null: false
    t.datetime "trashed_at"
    t.integer "trashed_by_id"
    t.integer "priority"
    t.integer "milestone_id"
    t.index ["board_id"], name: "index_cards_on_board_id"
    t.index ["column_id", "position"], name: "index_cards_on_column_id_and_position", unique: true
    t.index ["column_id"], name: "index_cards_on_column_id"
    t.index ["created_by_id"], name: "index_cards_on_created_by_id"
    t.index ["milestone_id"], name: "index_cards_on_milestone_id"
    t.index ["trashed_at"], name: "index_cards_on_trashed_at"
    t.index ["trashed_by_id"], name: "index_cards_on_trashed_by_id"
  end

  create_table "check_in_answers", force: :cascade do |t|
    t.integer "check_in_id", null: false
    t.integer "member_id", null: false
    t.date "asked_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["check_in_id", "asked_on"], name: "index_check_in_answers_on_check_in_id_and_asked_on"
    t.index ["check_in_id", "member_id", "asked_on"], name: "index_check_in_answers_uniqueness", unique: true
    t.index ["check_in_id"], name: "index_check_in_answers_on_check_in_id"
    t.index ["member_id"], name: "index_check_in_answers_on_member_id"
  end

  create_table "check_in_participants", force: :cascade do |t|
    t.integer "check_in_id", null: false
    t.integer "member_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["check_in_id", "member_id"], name: "index_check_in_participants_on_check_in_id_and_member_id", unique: true
    t.index ["check_in_id"], name: "index_check_in_participants_on_check_in_id"
    t.index ["member_id"], name: "index_check_in_participants_on_member_id"
  end

  create_table "check_ins", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "created_by_id", null: false
    t.string "question", null: false
    t.string "frequency", default: "weekly", null: false
    t.string "days_of_week", default: "1", null: false
    t.string "ask_time", default: "09:00", null: false
    t.string "timezone", default: "UTC", null: false
    t.boolean "paused", default: false, null: false
    t.date "last_asked_on"
    t.date "next_ask_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "day_of_month"
    t.index ["created_by_id"], name: "index_check_ins_on_created_by_id"
    t.index ["paused", "next_ask_on"], name: "index_check_ins_on_paused_and_next_ask_on"
    t.index ["project_id"], name: "index_check_ins_on_project_id"
  end

  create_table "column_automations", force: :cascade do |t|
    t.integer "column_id", null: false
    t.integer "auto_assign_agent_id"
    t.boolean "auto_enable_vote", default: false, null: false
    t.integer "configured_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["auto_assign_agent_id"], name: "index_column_automations_on_auto_assign_agent_id"
    t.index ["column_id"], name: "index_column_automations_on_column_id", unique: true
    t.index ["configured_by_id"], name: "index_column_automations_on_configured_by_id"
  end

  create_table "columns", force: :cascade do |t|
    t.integer "board_id", null: false
    t.string "name", null: false
    t.integer "position", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["board_id", "position"], name: "index_columns_on_board_id_and_position", unique: true
    t.index ["board_id"], name: "index_columns_on_board_id"
  end

  create_table "comments", force: :cascade do |t|
    t.string "commentable_type", null: false
    t.integer "commentable_id", null: false
    t.integer "author_id", null: false
    t.datetime "edited_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_comments_on_author_id"
    t.index ["commentable_type", "commentable_id", "created_at"], name: "index_comments_on_commentable_and_created_at"
  end

  create_table "connector_tokens", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "name", null: false
    t.string "digest", null: false
    t.datetime "last_used_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "last_seen_at"
    t.string "machine_name"
    t.index ["digest"], name: "index_connector_tokens_on_digest", unique: true
    t.index ["member_id"], name: "index_connector_tokens_on_member_id"
  end

  create_table "events", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "actor_id"
    t.string "eventable_type", null: false
    t.integer "eventable_id", null: false
    t.string "action", null: false
    t.string "detail"
    t.datetime "created_at", null: false
    t.integer "assignee_id"
    t.integer "work_request_id"
    t.integer "token_id"
    t.integer "comment_id"
    t.integer "link_connection_id"
    t.integer "blocker_id"
    t.index ["actor_id"], name: "index_events_on_actor_id"
    t.index ["assignee_id"], name: "index_events_on_assignee_id"
    t.index ["blocker_id"], name: "index_events_on_blocker_id"
    t.index ["comment_id"], name: "index_events_on_comment_id"
    t.index ["eventable_type", "eventable_id"], name: "index_events_on_eventable"
    t.index ["project_id", "id"], name: "index_events_on_project_id_and_id"
    t.index ["token_id"], name: "index_events_on_token_id"
    t.index ["work_request_id"], name: "index_events_on_work_request_id"
  end

  create_table "folders", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "parent_id"
    t.integer "created_by_id", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_folders_on_created_by_id"
    t.index ["parent_id"], name: "index_folders_on_parent_id"
    t.index ["project_id", "parent_id", "position"], name: "index_folders_on_project_id_and_parent_id_and_position"
    t.index ["project_id"], name: "index_folders_on_project_id"
  end

  create_table "github_links", force: :cascade do |t|
    t.integer "card_id", null: false
    t.integer "project_id", null: false
    t.string "repo", null: false
    t.string "kind", null: false
    t.integer "number", null: false
    t.string "url", null: false
    t.string "title"
    t.string "state", default: "open", null: false
    t.string "ci_status"
    t.string "head_sha"
    t.boolean "auto_complete", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["card_id", "repo", "number"], name: "index_github_links_on_card_id_and_repo_and_number", unique: true
    t.index ["card_id"], name: "index_github_links_on_card_id"
    t.index ["project_id", "head_sha"], name: "index_github_links_on_project_id_and_head_sha"
    t.index ["project_id", "repo", "number"], name: "index_github_links_on_project_id_and_repo_and_number"
    t.index ["project_id"], name: "index_github_links_on_project_id"
  end

  create_table "hill_chart_points", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "trackable_type", null: false
    t.integer "trackable_id", null: false
    t.integer "position", default: 0, null: false
    t.string "color", default: "pine", null: false
    t.integer "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "hidden", default: false, null: false
    t.index ["project_id"], name: "index_hill_chart_points_on_project_id"
    t.index ["trackable_type", "trackable_id"], name: "index_hill_chart_points_on_trackable", unique: true
    t.index ["updated_by_id"], name: "index_hill_chart_points_on_updated_by_id"
  end

  create_table "hill_chart_snapshots", force: :cascade do |t|
    t.integer "hill_chart_point_id", null: false
    t.integer "position", null: false
    t.integer "recorded_by_id"
    t.datetime "created_at", null: false
    t.index ["hill_chart_point_id"], name: "index_hill_chart_snapshots_on_hill_chart_point_id"
    t.index ["recorded_by_id"], name: "index_hill_chart_snapshots_on_recorded_by_id"
  end

  create_table "idempotency_keys", force: :cascade do |t|
    t.integer "access_token_id", null: false
    t.string "key", null: false
    t.string "fingerprint", null: false
    t.integer "status"
    t.text "body"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["access_token_id", "key"], name: "index_idempotency_keys_on_access_token_id_and_key", unique: true
    t.index ["created_at"], name: "index_idempotency_keys_on_created_at"
  end

  create_table "invitations", force: :cascade do |t|
    t.string "token", null: false
    t.integer "created_by_id", null: false
    t.integer "used_by_id"
    t.datetime "expires_at", null: false
    t.datetime "used_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "project_id"
    t.string "role", default: "member", null: false
    t.string "email_address"
    t.index ["created_by_id"], name: "index_invitations_on_created_by_id"
    t.index ["project_id"], name: "index_invitations_on_project_id"
    t.index ["token"], name: "index_invitations_on_token", unique: true
    t.index ["used_by_id"], name: "index_invitations_on_used_by_id"
  end

  create_table "item_links", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "source_type", null: false
    t.integer "source_id", null: false
    t.string "target_type", null: false
    t.integer "target_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id"], name: "index_item_links_on_project_id"
    t.index ["source_type", "source_id", "target_type", "target_id"], name: "index_item_links_uniqueness", unique: true
    t.index ["target_type", "target_id"], name: "index_item_links_on_target"
  end

  create_table "labels", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "name", null: false
    t.string "color", default: "stone", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "name"], name: "index_labels_on_project_id_and_name", unique: true
    t.index ["project_id"], name: "index_labels_on_project_id"
  end

  create_table "link_connections", force: :cascade do |t|
    t.string "public_id", null: false
    t.integer "created_by_id", null: false
    t.string "role", null: false
    t.string "local_origin", null: false
    t.string "peer_app", null: false
    t.string "peer_version", null: false
    t.string "peer_instance_id", null: false
    t.string "peer_origin", null: false
    t.string "peer_server_origin"
    t.boolean "peer_receives_push", default: true, null: false
    t.string "status", default: "active", null: false
    t.string "status_reason"
    t.datetime "paused_at"
    t.datetime "revoked_at"
    t.text "scopes_granted_to_peer"
    t.text "scopes_granted_by_peer"
    t.text "allowed_template_ids"
    t.boolean "allow_private", default: false, null: false
    t.string "incoming_token_digest"
    t.text "incoming_signing_secret_ciphertext"
    t.text "outgoing_token_ciphertext"
    t.text "outgoing_signing_secret_ciphertext"
    t.string "last_error"
    t.datetime "last_delivered_at"
    t.integer "dead_deliveries", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_link_connections_on_created_by_id"
    t.index ["incoming_token_digest"], name: "index_link_connections_on_incoming_token_digest", unique: true
    t.index ["peer_instance_id"], name: "index_link_connections_on_peer_instance_id"
    t.index ["public_id"], name: "index_link_connections_on_public_id", unique: true
  end

  create_table "link_events", force: :cascade do |t|
    t.integer "link_connection_id", null: false
    t.string "event_id", null: false
    t.string "event_type", null: false
    t.text "body", null: false
    t.datetime "occurred_at", null: false
    t.string "delivery_state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.string "last_error"
    t.datetime "delivered_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_link_events_on_created_at"
    t.index ["link_connection_id", "event_id"], name: "index_link_events_on_link_connection_id_and_event_id", unique: true
    t.index ["link_connection_id"], name: "index_link_events_on_link_connection_id"
  end

  create_table "link_external_links", force: :cascade do |t|
    t.integer "link_connection_id", null: false
    t.integer "project_id", null: false
    t.integer "card_id"
    t.string "remote_app", null: false
    t.string "remote_type", null: false
    t.string "remote_id", null: false
    t.string "remote_url", null: false
    t.string "title"
    t.string "subtitle"
    t.string "status"
    t.boolean "visible_to_clients", default: false, null: false
    t.datetime "preview_fetched_at"
    t.boolean "preview_missing", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "todo_id"
    t.boolean "pending", default: false, null: false
    t.index ["card_id"], name: "index_link_external_links_on_card_id"
    t.index ["link_connection_id", "project_id", "card_id", "todo_id", "remote_type", "remote_id"], name: "index_link_external_links_uniqueness", unique: true
    t.index ["link_connection_id"], name: "index_link_external_links_on_link_connection_id"
    t.index ["project_id"], name: "index_link_external_links_on_project_id"
    t.index ["todo_id"], name: "index_link_external_links_on_todo_id"
  end

  create_table "link_idempotency_keys", force: :cascade do |t|
    t.integer "link_connection_id", null: false
    t.string "key", null: false
    t.string "fingerprint", null: false
    t.integer "status"
    t.text "body"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_link_idempotency_keys_on_created_at"
    t.index ["link_connection_id", "key"], name: "index_link_idempotency_keys_on_link_connection_id_and_key", unique: true
    t.index ["link_connection_id"], name: "index_link_idempotency_keys_on_link_connection_id"
  end

  create_table "link_identities", force: :cascade do |t|
    t.string "instance_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["instance_id"], name: "index_link_identities_on_instance_id", unique: true
  end

  create_table "link_pairing_codes", force: :cascade do |t|
    t.integer "created_by_id", null: false
    t.string "code_digest", null: false
    t.text "scopes"
    t.text "allowed_template_ids"
    t.boolean "allow_private", default: false, null: false
    t.integer "failed_attempts", default: 0, null: false
    t.datetime "expires_at", null: false
    t.datetime "used_at"
    t.datetime "voided_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code_digest"], name: "index_link_pairing_codes_on_code_digest", unique: true
    t.index ["created_by_id"], name: "index_link_pairing_codes_on_created_by_id"
  end

  create_table "link_received_events", force: :cascade do |t|
    t.integer "link_connection_id", null: false
    t.string "event_id", null: false
    t.string "event_type", null: false
    t.text "body", null: false
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["link_connection_id", "event_id"], name: "index_link_received_events_on_link_connection_id_and_event_id", unique: true
    t.index ["link_connection_id"], name: "index_link_received_events_on_link_connection_id"
  end

  create_table "members", force: :cascade do |t|
    t.string "name", null: false
    t.string "kind", default: "person", null: false
    t.boolean "owner", default: false, null: false
    t.string "email_address"
    t.string "password_digest"
    t.datetime "removed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "owned_by_id"
    t.string "title", limit: 100
    t.string "location", limit: 100
    t.string "status", limit: 140
    t.boolean "create_project", default: false, null: false
    t.boolean "client_account", default: false, null: false
    t.datetime "work_asked_at"
    t.index ["email_address"], name: "index_members_on_email_address", unique: true
    t.index ["kind"], name: "index_members_on_kind"
    t.index ["owned_by_id"], name: "index_members_on_owned_by_id"
    t.index ["owner"], name: "index_members_on_one_owner", unique: true, where: "owner = 1"
  end

  create_table "memberships", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "member_id", null: false
    t.string "role", default: "member", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_memberships_on_member_id"
    t.index ["project_id", "member_id"], name: "index_memberships_on_project_id_and_member_id", unique: true
    t.index ["project_id"], name: "index_memberships_on_project_id"
  end

  create_table "mentions", force: :cascade do |t|
    t.string "source_type", null: false
    t.integer "source_id", null: false
    t.integer "project_id", null: false
    t.integer "member_id", null: false
    t.integer "mentioned_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id", "created_at"], name: "index_mentions_on_member_id_and_created_at"
    t.index ["mentioned_by_id"], name: "index_mentions_on_mentioned_by_id"
    t.index ["project_id"], name: "index_mentions_on_project_id"
    t.index ["source_type", "source_id", "member_id"], name: "index_mentions_on_source_type_and_source_id_and_member_id", unique: true
  end

  create_table "messages", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "author_id", null: false
    t.integer "last_edited_by_id"
    t.string "title", null: false
    t.datetime "published_at"
    t.datetime "edited_at"
    t.datetime "pinned_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "category"
    t.integer "notified_count", default: 0, null: false
    t.boolean "visible_to_clients", default: false, null: false
    t.datetime "trashed_at"
    t.integer "trashed_by_id"
    t.index ["author_id"], name: "index_messages_on_author_id"
    t.index ["last_edited_by_id"], name: "index_messages_on_last_edited_by_id"
    t.index ["project_id", "category"], name: "index_messages_on_project_id_and_category"
    t.index ["project_id", "published_at"], name: "index_messages_on_project_id_and_published_at"
    t.index ["project_id"], name: "index_messages_on_project_id"
    t.index ["trashed_at"], name: "index_messages_on_trashed_at"
    t.index ["trashed_by_id"], name: "index_messages_on_trashed_by_id"
  end

  create_table "milestones", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "created_by_id", null: false
    t.string "name", null: false
    t.date "due_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_milestones_on_created_by_id"
    t.index ["project_id", "due_on", "id"], name: "index_milestones_on_project_id_and_due_on_and_id"
    t.index ["project_id"], name: "index_milestones_on_project_id"
  end

  create_table "note_revisions", force: :cascade do |t|
    t.integer "note_id", null: false
    t.integer "editor_id"
    t.string "title", null: false
    t.text "body_html"
    t.text "body_plain"
    t.datetime "created_at", null: false
    t.index ["editor_id"], name: "index_note_revisions_on_editor_id"
    t.index ["note_id", "created_at"], name: "index_note_revisions_on_note_id_and_created_at"
    t.index ["note_id"], name: "index_note_revisions_on_note_id"
  end

  create_table "notes", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "author_id", null: false
    t.integer "last_edited_by_id"
    t.string "title", null: false
    t.integer "position", default: 0, null: false
    t.datetime "published_at"
    t.datetime "edited_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "folder_id"
    t.boolean "visible_to_clients", default: false, null: false
    t.datetime "trashed_at"
    t.integer "trashed_by_id"
    t.index ["author_id"], name: "index_notes_on_author_id"
    t.index ["folder_id"], name: "index_notes_on_folder_id"
    t.index ["last_edited_by_id"], name: "index_notes_on_last_edited_by_id"
    t.index ["project_id", "position"], name: "index_notes_on_project_id_and_position"
    t.index ["project_id"], name: "index_notes_on_project_id"
    t.index ["trashed_at"], name: "index_notes_on_trashed_at"
    t.index ["trashed_by_id"], name: "index_notes_on_trashed_by_id"
  end

  create_table "notification_preferences", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "kind", null: false
    t.boolean "push", default: true, null: false
    t.boolean "email", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id", "kind"], name: "index_notification_preferences_on_member_id_and_kind", unique: true
  end

  create_table "notifications", force: :cascade do |t|
    t.integer "member_id", null: false
    t.integer "actor_id"
    t.string "subject_type"
    t.integer "subject_id"
    t.string "kind", null: false
    t.string "title", null: false
    t.string "body", null: false
    t.string "path", null: false
    t.boolean "email_pending", default: false, null: false
    t.datetime "emailed_at"
    t.datetime "created_at", null: false
    t.datetime "read_at"
    t.index ["actor_id"], name: "index_notifications_on_actor_id"
    t.index ["member_id", "email_pending"], name: "index_notifications_on_member_id_and_email_pending"
    t.index ["member_id", "id"], name: "index_notifications_on_member_id_and_id"
    t.index ["member_id", "read_at"], name: "index_notifications_on_member_id_and_read_at"
    t.index ["subject_type", "subject_id"], name: "index_notifications_on_subject"
  end

  create_table "personal_notes", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "title", null: false
    t.text "body"
    t.boolean "pinned", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id", "pinned", "updated_at"], name: "index_personal_notes_on_member_id_and_pinned_and_updated_at"
    t.index ["member_id"], name: "index_personal_notes_on_member_id"
  end

  create_table "pins", force: :cascade do |t|
    t.integer "member_id", null: false
    t.integer "project_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id", "project_id"], name: "index_pins_on_member_id_and_project_id", unique: true
    t.index ["member_id"], name: "index_pins_on_member_id"
    t.index ["project_id"], name: "index_pins_on_project_id"
  end

  create_table "project_files", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "folder_id"
    t.integer "uploaded_by_id", null: false
    t.string "title", null: false
    t.text "description"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "trashed_at"
    t.integer "trashed_by_id"
    t.boolean "visible_to_clients", default: false, null: false
    t.index ["folder_id"], name: "index_project_files_on_folder_id"
    t.index ["project_id", "folder_id", "position"], name: "index_project_files_on_project_id_and_folder_id_and_position"
    t.index ["project_id"], name: "index_project_files_on_project_id"
    t.index ["trashed_at"], name: "index_project_files_on_trashed_at"
    t.index ["trashed_by_id"], name: "index_project_files_on_trashed_by_id"
    t.index ["uploaded_by_id"], name: "index_project_files_on_uploaded_by_id"
  end

  create_table "project_folders", force: :cascade do |t|
    t.string "name", limit: 80, null: false
    t.integer "position", default: 0, null: false
    t.integer "created_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_project_folders_on_created_by_id"
  end

  create_table "project_links", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "folder_id"
    t.integer "created_by_id", null: false
    t.string "title", null: false
    t.string "url", null: false
    t.text "description"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "trashed_at"
    t.integer "trashed_by_id"
    t.boolean "visible_to_clients", default: false, null: false
    t.index ["created_by_id"], name: "index_project_links_on_created_by_id"
    t.index ["folder_id"], name: "index_project_links_on_folder_id"
    t.index ["project_id", "folder_id", "position"], name: "index_project_links_on_project_id_and_folder_id_and_position"
    t.index ["project_id"], name: "index_project_links_on_project_id"
    t.index ["trashed_at"], name: "index_project_links_on_trashed_at"
    t.index ["trashed_by_id"], name: "index_project_links_on_trashed_by_id"
  end

  create_table "projects", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.integer "created_by_id", null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "template", default: false, null: false
    t.text "enabled_tools"
    t.string "github_repo"
    t.string "github_webhook_secret"
    t.integer "project_folder_id"
    t.index ["archived_at"], name: "index_projects_on_archived_at"
    t.index ["created_by_id"], name: "index_projects_on_created_by_id"
    t.index ["project_folder_id"], name: "index_projects_on_project_folder_id"
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.integer "member_id", null: false
    t.integer "session_id"
    t.string "endpoint", null: false
    t.string "p256dh", null: false
    t.string "auth", null: false
    t.string "device_name", null: false
    t.datetime "last_sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["member_id"], name: "index_push_subscriptions_on_member_id"
    t.index ["session_id"], name: "index_push_subscriptions_on_session_id"
  end

  create_table "reactions", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "reactable_type", null: false
    t.integer "reactable_id", null: false
    t.integer "member_id", null: false
    t.string "emoji", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_reactions_on_member_id"
    t.index ["project_id"], name: "index_reactions_on_project_id"
    t.index ["reactable_type", "reactable_id", "member_id", "emoji"], name: "index_reactions_uniqueness", unique: true
    t.index ["reactable_type", "reactable_id"], name: "index_reactions_on_reactable"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "token"
    t.index ["member_id"], name: "index_sessions_on_member_id"
    t.index ["token"], name: "index_sessions_on_token", unique: true
  end

  create_table "share_links", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "shareable_type", null: false
    t.integer "shareable_id", null: false
    t.integer "created_by_id", null: false
    t.string "digest", null: false
    t.datetime "expires_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_share_links_on_created_by_id"
    t.index ["digest"], name: "index_share_links_on_digest", unique: true
    t.index ["project_id"], name: "index_share_links_on_project_id"
    t.index ["shareable_type", "shareable_id"], name: "index_share_links_on_shareable"
  end

  create_table "steps", force: :cascade do |t|
    t.integer "card_id", null: false
    t.integer "assignee_id"
    t.string "title", null: false
    t.integer "position", null: false
    t.date "due_on"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assignee_id"], name: "index_steps_on_assignee_id"
    t.index ["card_id", "position"], name: "index_steps_on_card_id_and_position", unique: true
    t.index ["card_id"], name: "index_steps_on_card_id"
  end

  create_table "subscriptions", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "subscribable_type", null: false
    t.integer "subscribable_id", null: false
    t.boolean "subscribed", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id", "subscribable_type", "subscribable_id"], name: "index_subscriptions_uniqueness", unique: true
    t.index ["member_id"], name: "index_subscriptions_on_member_id"
    t.index ["subscribable_type", "subscribable_id", "subscribed"], name: "index_subscriptions_on_subscribable_and_subscribed"
  end

  create_table "todo_assignments", force: :cascade do |t|
    t.integer "todo_id", null: false
    t.integer "member_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_todo_assignments_on_member_id"
    t.index ["todo_id", "member_id"], name: "index_todo_assignments_on_todo_id_and_member_id", unique: true
    t.index ["todo_id"], name: "index_todo_assignments_on_todo_id"
  end

  create_table "todo_groups", force: :cascade do |t|
    t.integer "todo_list_id", null: false
    t.string "name", null: false
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["todo_list_id", "position"], name: "index_todo_groups_on_todo_list_id_and_position", unique: true
    t.index ["todo_list_id"], name: "index_todo_groups_on_todo_list_id"
  end

  create_table "todo_lists", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "created_by_id", null: false
    t.string "name", null: false
    t.integer "position"
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "visible_to_clients", default: false, null: false
    t.integer "milestone_id"
    t.index ["created_by_id"], name: "index_todo_lists_on_created_by_id"
    t.index ["milestone_id"], name: "index_todo_lists_on_milestone_id"
    t.index ["project_id", "position"], name: "index_todo_lists_on_project_id_and_position", unique: true
    t.index ["project_id"], name: "index_todo_lists_on_project_id"
  end

  create_table "todos", force: :cascade do |t|
    t.integer "todo_list_id", null: false
    t.integer "created_by_id", null: false
    t.string "title", null: false
    t.integer "position"
    t.date "due_on"
    t.datetime "completed_at"
    t.integer "completed_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "todo_group_id"
    t.string "recurrence_rule", default: "none", null: false
    t.boolean "on_hold", default: false, null: false
    t.string "on_hold_reason"
    t.datetime "trashed_at"
    t.integer "trashed_by_id"
    t.index ["completed_by_id"], name: "index_todos_on_completed_by_id"
    t.index ["created_by_id"], name: "index_todos_on_created_by_id"
    t.index ["todo_group_id"], name: "index_todos_on_todo_group_id"
    t.index ["todo_list_id", "position"], name: "index_todos_on_todo_list_id_and_position", unique: true
    t.index ["todo_list_id"], name: "index_todos_on_todo_list_id"
    t.index ["trashed_at"], name: "index_todos_on_trashed_at"
    t.index ["trashed_by_id"], name: "index_todos_on_trashed_by_id"
  end

  create_table "votes", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "votable_type", null: false
    t.integer "votable_id", null: false
    t.integer "created_by_id", null: false
    t.integer "quorum", default: 2, null: false
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_votes_on_created_by_id"
    t.index ["project_id"], name: "index_votes_on_project_id"
    t.index ["votable_type", "votable_id"], name: "index_votes_on_votable_type_and_votable_id", unique: true
  end

  create_table "webhook_deliveries", force: :cascade do |t|
    t.integer "webhook_id", null: false
    t.string "event", null: false
    t.string "delivery_id", null: false
    t.integer "status_code"
    t.string "error"
    t.text "response_snippet"
    t.integer "attempt", default: 1, null: false
    t.text "payload_json"
    t.datetime "delivered_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["delivery_id"], name: "index_webhook_deliveries_on_delivery_id"
    t.index ["webhook_id", "delivered_at"], name: "index_webhook_deliveries_on_webhook_id_and_delivered_at"
    t.index ["webhook_id"], name: "index_webhook_deliveries_on_webhook_id"
  end

  create_table "webhooks", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "created_by_id", null: false
    t.string "url", null: false
    t.string "secret", null: false
    t.text "events", default: "[]", null: false
    t.boolean "active", default: true, null: false
    t.integer "last_status_code"
    t.datetime "last_delivered_at"
    t.string "last_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "paused_by_restore_at"
    t.index ["created_by_id"], name: "index_webhooks_on_created_by_id"
    t.index ["project_id"], name: "index_webhooks_on_project_id"
  end

  create_table "work_request_logs", force: :cascade do |t|
    t.integer "work_request_id", null: false
    t.string "kind", default: "info", null: false
    t.string "message", null: false
    t.datetime "created_at", null: false
    t.index ["work_request_id", "id"], name: "index_work_request_logs_on_work_request_id_and_id"
    t.index ["work_request_id"], name: "index_work_request_logs_on_work_request_id"
  end

  create_table "work_requests", force: :cascade do |t|
    t.integer "agent_id", null: false
    t.integer "requested_by_id", null: false
    t.integer "project_id", null: false
    t.string "item_type", null: false
    t.integer "item_id", null: false
    t.string "status", default: "queued", null: false
    t.string "title", null: false
    t.text "description", default: "", null: false
    t.string "path", null: false
    t.integer "handouts", default: 0, null: false
    t.datetime "handed_out_at"
    t.string "claim"
    t.datetime "started_at"
    t.datetime "ended_at"
    t.integer "exit_status"
    t.string "reason"
    t.integer "cancelled_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "taken_by_agent", default: false, null: false
    t.index ["agent_id"], name: "index_work_requests_on_agent_id"
    t.index ["cancelled_by_id"], name: "index_work_requests_on_cancelled_by_id"
    t.index ["item_type", "item_id", "agent_id"], name: "index_work_requests_one_unfinished", unique: true, where: "status IN ('queued', 'started')"
    t.index ["item_type", "item_id"], name: "index_work_requests_on_item"
    t.index ["project_id"], name: "index_work_requests_on_project_id"
    t.index ["requested_by_id"], name: "index_work_requests_on_requested_by_id"
    t.index ["status", "agent_id", "id"], name: "index_work_requests_on_status_and_agent_id_and_id"
  end

  add_foreign_key "access_tokens", "members"
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "agent_starters", "members"
  add_foreign_key "agent_starters", "members", column: "agent_id"
  add_foreign_key "ballots", "members"
  add_foreign_key "ballots", "votes"
  add_foreign_key "boards", "columns", column: "finishing_column_id", on_delete: :nullify
  add_foreign_key "boards", "members", column: "created_by_id"
  add_foreign_key "boards", "projects"
  add_foreign_key "bookmarks", "members"
  add_foreign_key "calendar_event_attendees", "calendar_events"
  add_foreign_key "calendar_event_attendees", "members"
  add_foreign_key "calendar_events", "members", column: "created_by_id"
  add_foreign_key "calendar_events", "projects"
  add_foreign_key "calendar_feeds", "members"
  add_foreign_key "calendar_feeds", "projects"
  add_foreign_key "card_assignments", "cards"
  add_foreign_key "card_assignments", "members"
  add_foreign_key "card_dependencies", "cards", column: "blocker_id", on_delete: :cascade
  add_foreign_key "card_dependencies", "cards", on_delete: :cascade
  add_foreign_key "card_labels", "cards"
  add_foreign_key "card_labels", "labels"
  add_foreign_key "cards", "boards"
  add_foreign_key "cards", "columns"
  add_foreign_key "cards", "members", column: "created_by_id"
  add_foreign_key "cards", "members", column: "trashed_by_id"
  add_foreign_key "cards", "milestones", on_delete: :nullify
  add_foreign_key "check_in_answers", "check_ins"
  add_foreign_key "check_in_answers", "members"
  add_foreign_key "check_in_participants", "check_ins"
  add_foreign_key "check_in_participants", "members"
  add_foreign_key "check_ins", "members", column: "created_by_id"
  add_foreign_key "check_ins", "projects"
  add_foreign_key "column_automations", "columns"
  add_foreign_key "column_automations", "members", column: "auto_assign_agent_id"
  add_foreign_key "column_automations", "members", column: "configured_by_id"
  add_foreign_key "columns", "boards"
  add_foreign_key "comments", "members", column: "author_id"
  add_foreign_key "connector_tokens", "members"
  add_foreign_key "events", "access_tokens", column: "token_id", on_delete: :nullify
  add_foreign_key "events", "members", column: "actor_id"
  add_foreign_key "events", "members", column: "assignee_id"
  add_foreign_key "events", "projects"
  add_foreign_key "events", "work_requests", on_delete: :cascade
  add_foreign_key "folders", "folders", column: "parent_id"
  add_foreign_key "folders", "members", column: "created_by_id"
  add_foreign_key "folders", "projects"
  add_foreign_key "github_links", "cards"
  add_foreign_key "github_links", "projects"
  add_foreign_key "hill_chart_points", "members", column: "updated_by_id"
  add_foreign_key "hill_chart_points", "projects"
  add_foreign_key "hill_chart_snapshots", "hill_chart_points", on_delete: :cascade
  add_foreign_key "hill_chart_snapshots", "members", column: "recorded_by_id"
  add_foreign_key "idempotency_keys", "access_tokens", on_delete: :cascade
  add_foreign_key "invitations", "members", column: "created_by_id"
  add_foreign_key "invitations", "members", column: "used_by_id"
  add_foreign_key "invitations", "projects", on_delete: :nullify
  add_foreign_key "item_links", "projects"
  add_foreign_key "labels", "projects"
  add_foreign_key "link_connections", "members", column: "created_by_id"
  add_foreign_key "link_events", "link_connections", on_delete: :cascade
  add_foreign_key "link_external_links", "cards", on_delete: :cascade
  add_foreign_key "link_external_links", "link_connections", on_delete: :cascade
  add_foreign_key "link_external_links", "projects", on_delete: :cascade
  add_foreign_key "link_external_links", "todos", on_delete: :cascade
  add_foreign_key "link_idempotency_keys", "link_connections", on_delete: :cascade
  add_foreign_key "link_pairing_codes", "members", column: "created_by_id"
  add_foreign_key "link_received_events", "link_connections", on_delete: :cascade
  add_foreign_key "members", "members", column: "owned_by_id"
  add_foreign_key "memberships", "members"
  add_foreign_key "memberships", "projects"
  add_foreign_key "mentions", "members"
  add_foreign_key "mentions", "members", column: "mentioned_by_id"
  add_foreign_key "mentions", "projects"
  add_foreign_key "messages", "members", column: "author_id"
  add_foreign_key "messages", "members", column: "last_edited_by_id"
  add_foreign_key "messages", "members", column: "trashed_by_id"
  add_foreign_key "messages", "projects"
  add_foreign_key "milestones", "members", column: "created_by_id"
  add_foreign_key "milestones", "projects"
  add_foreign_key "note_revisions", "members", column: "editor_id"
  add_foreign_key "note_revisions", "notes"
  add_foreign_key "notes", "folders"
  add_foreign_key "notes", "members", column: "author_id"
  add_foreign_key "notes", "members", column: "last_edited_by_id"
  add_foreign_key "notes", "members", column: "trashed_by_id"
  add_foreign_key "notes", "projects"
  add_foreign_key "notification_preferences", "members"
  add_foreign_key "notifications", "members"
  add_foreign_key "notifications", "members", column: "actor_id"
  add_foreign_key "personal_notes", "members"
  add_foreign_key "pins", "members"
  add_foreign_key "pins", "projects"
  add_foreign_key "project_files", "folders"
  add_foreign_key "project_files", "members", column: "trashed_by_id"
  add_foreign_key "project_files", "members", column: "uploaded_by_id"
  add_foreign_key "project_files", "projects"
  add_foreign_key "project_folders", "members", column: "created_by_id"
  add_foreign_key "project_links", "folders"
  add_foreign_key "project_links", "members", column: "created_by_id"
  add_foreign_key "project_links", "members", column: "trashed_by_id"
  add_foreign_key "project_links", "projects"
  add_foreign_key "projects", "members", column: "created_by_id"
  add_foreign_key "projects", "project_folders", on_delete: :nullify
  add_foreign_key "push_subscriptions", "members"
  add_foreign_key "push_subscriptions", "sessions", on_delete: :cascade
  add_foreign_key "reactions", "members"
  add_foreign_key "reactions", "projects"
  add_foreign_key "sessions", "members"
  add_foreign_key "share_links", "members", column: "created_by_id"
  add_foreign_key "share_links", "projects"
  add_foreign_key "steps", "cards"
  add_foreign_key "steps", "members", column: "assignee_id"
  add_foreign_key "subscriptions", "members"
  add_foreign_key "todo_assignments", "members"
  add_foreign_key "todo_assignments", "todos"
  add_foreign_key "todo_groups", "todo_lists"
  add_foreign_key "todo_lists", "members", column: "created_by_id"
  add_foreign_key "todo_lists", "milestones", on_delete: :nullify
  add_foreign_key "todo_lists", "projects"
  add_foreign_key "todos", "members", column: "completed_by_id"
  add_foreign_key "todos", "members", column: "created_by_id"
  add_foreign_key "todos", "members", column: "trashed_by_id"
  add_foreign_key "todos", "todo_groups"
  add_foreign_key "todos", "todo_lists"
  add_foreign_key "votes", "members", column: "created_by_id"
  add_foreign_key "votes", "projects"
  add_foreign_key "webhook_deliveries", "webhooks"
  add_foreign_key "webhooks", "members", column: "created_by_id"
  add_foreign_key "webhooks", "projects"
  add_foreign_key "work_request_logs", "work_requests"
  add_foreign_key "work_requests", "members", column: "agent_id"
  add_foreign_key "work_requests", "members", column: "cancelled_by_id"
  add_foreign_key "work_requests", "members", column: "requested_by_id"
  add_foreign_key "work_requests", "projects"

  # Virtual tables defined in this database.
  # Note that virtual tables may not work with other database engines. Be careful if changing database.
  create_virtual_table "search_entries", "fts5", ["title", "body", "searchable_type UNINDEXED", "searchable_id UNINDEXED", "project_id UNINDEXED", "private_to_id UNINDEXED", "client_visible UNINDEXED", "done UNINDEXED", "tokenize='unicode61 remove_diacritics 2'"]
end
