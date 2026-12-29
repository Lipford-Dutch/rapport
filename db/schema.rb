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

ActiveRecord::Schema[8.1].define(version: 2026_12_29_210000) do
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

  create_table "activities", force: :cascade do |t|
    t.string "subject_type", null: false
    t.integer "subject_id", null: false
    t.string "kind", null: false
    t.text "body", null: false
    t.datetime "occurred_at", null: false
    t.integer "user_id"
    t.string "agent_name"
    t.boolean "system_entry", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "pinned_at"
    t.string "link_event_id"
    t.string "link_url"
    t.index ["link_event_id", "subject_type", "subject_id"], name: "index_activities_on_link_event_and_subject", unique: true, where: "link_event_id IS NOT NULL"
    t.index ["subject_type", "subject_id", "occurred_at"], name: "idx_on_subject_type_subject_id_occurred_at_b88bf398ae"
    t.index ["subject_type", "subject_id", "pinned_at"], name: "index_activities_on_subject_type_and_subject_id_and_pinned_at"
    t.index ["user_id"], name: "index_activities_on_user_id"
  end

  create_table "api_idempotency_keys", force: :cascade do |t|
    t.integer "api_token_id", null: false
    t.string "idempotency_key", null: false
    t.string "http_method", null: false
    t.string "request_path", null: false
    t.string "request_fingerprint", null: false
    t.integer "response_status", null: false
    t.string "response_content_type", null: false
    t.text "response_body", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.boolean "in_progress", default: false, null: false
    t.index ["api_token_id", "idempotency_key"], name: "index_api_idempotency_keys_on_api_token_id_and_idempotency_key", unique: true
    t.index ["api_token_id"], name: "index_api_idempotency_keys_on_api_token_id"
    t.index ["expires_at"], name: "index_api_idempotency_keys_on_expires_at"
  end

  create_table "api_tokens", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "name", null: false
    t.string "agent_label"
    t.string "access_level", default: "read_write", null: false
    t.string "prefix", null: false
    t.string "digest", null: false
    t.datetime "expires_at"
    t.datetime "last_used_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["digest"], name: "index_api_tokens_on_digest", unique: true
    t.index ["user_id", "revoked_at"], name: "index_api_tokens_on_user_id_and_revoked_at"
    t.index ["user_id"], name: "index_api_tokens_on_user_id"
  end

  create_table "companies", force: :cascade do |t|
    t.string "name", null: false
    t.string "website"
    t.string "phone"
    t.text "address"
    t.text "notes"
    t.string "external_id"
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "custom_values", default: {}, null: false
    t.datetime "last_activity_at"
    t.integer "owner_id"
    t.index ["archived_at"], name: "index_companies_on_archived_at"
    t.index ["external_id"], name: "index_companies_on_external_id", unique: true, where: "external_id IS NOT NULL"
    t.index ["last_activity_at"], name: "index_companies_on_last_activity_at"
    t.index ["name"], name: "index_companies_on_name"
    t.index ["owner_id"], name: "index_companies_on_owner_id"
  end

  create_table "contacts", force: :cascade do |t|
    t.string "first_name", null: false
    t.string "last_name"
    t.string "email"
    t.string "phone"
    t.string "title"
    t.text "notes"
    t.integer "company_id"
    t.string "external_id"
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "custom_values", default: {}, null: false
    t.datetime "last_activity_at"
    t.integer "owner_id"
    t.index ["archived_at"], name: "index_contacts_on_archived_at"
    t.index ["company_id"], name: "index_contacts_on_company_id"
    t.index ["email"], name: "index_contacts_on_email"
    t.index ["external_id"], name: "index_contacts_on_external_id", unique: true, where: "external_id IS NOT NULL"
    t.index ["last_activity_at"], name: "index_contacts_on_last_activity_at"
    t.index ["last_name", "first_name"], name: "index_contacts_on_last_name_and_first_name"
    t.index ["owner_id"], name: "index_contacts_on_owner_id"
  end

  create_table "custom_fields", force: :cascade do |t|
    t.string "record_type", null: false
    t.string "key", null: false
    t.string "label", null: false
    t.string "field_type", null: false
    t.json "options", default: [], null: false
    t.boolean "required", default: false, null: false
    t.integer "position", default: 0, null: false
    t.string "group_name"
    t.datetime "retired_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "pack_name"
    t.index ["record_type", "key"], name: "index_custom_fields_on_record_type_and_key", unique: true
    t.index ["record_type", "retired_at", "position"], name: "index_custom_fields_on_record_type_and_retired_at_and_position"
  end

  create_table "deal_stage_changes", force: :cascade do |t|
    t.integer "deal_id", null: false
    t.integer "from_stage_id"
    t.integer "to_stage_id", null: false
    t.integer "changed_by_id"
    t.string "agent_name"
    t.datetime "changed_at", null: false
    t.index ["deal_id", "changed_at"], name: "index_deal_stage_changes_on_deal_id_and_changed_at"
    t.index ["to_stage_id", "changed_at"], name: "index_deal_stage_changes_on_to_stage_id_and_changed_at"
  end

  create_table "deals", force: :cascade do |t|
    t.string "name", null: false
    t.integer "contact_id"
    t.integer "company_id"
    t.decimal "value", precision: 14, scale: 2, default: "0.0", null: false
    t.integer "owner_id", null: false
    t.integer "pipeline_id", null: false
    t.integer "stage_id", null: false
    t.string "status", default: "open", null: false
    t.datetime "closed_at"
    t.text "lost_reason"
    t.string "external_id"
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "custom_values", default: {}, null: false
    t.datetime "last_activity_at"
    t.date "expected_close_on"
    t.integer "inbound_webhook_id"
    t.index ["company_id"], name: "index_deals_on_company_id"
    t.index ["contact_id"], name: "index_deals_on_contact_id"
    t.index ["expected_close_on"], name: "index_deals_on_expected_close_on"
    t.index ["external_id"], name: "index_deals_on_external_id", unique: true, where: "external_id IS NOT NULL"
    t.index ["inbound_webhook_id"], name: "index_deals_on_inbound_webhook_id"
    t.index ["last_activity_at"], name: "index_deals_on_last_activity_at"
    t.index ["owner_id"], name: "index_deals_on_owner_id"
    t.index ["pipeline_id"], name: "index_deals_on_pipeline_id"
    t.index ["stage_id"], name: "index_deals_on_stage_id"
    t.index ["status", "archived_at"], name: "index_deals_on_status_and_archived_at"
  end

  create_table "dismissed_duplicates", force: :cascade do |t|
    t.string "record_type", null: false
    t.integer "first_id", null: false
    t.integer "second_id", null: false
    t.integer "dismissed_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["dismissed_by_id"], name: "index_dismissed_duplicates_on_dismissed_by_id"
    t.index ["record_type", "first_id", "second_id"], name: "index_dismissed_duplicates_uniqueness", unique: true
  end

  create_table "domain_events", force: :cascade do |t|
    t.string "event_type", null: false
    t.string "subject_type", null: false
    t.integer "subject_id", null: false
    t.integer "actor_id"
    t.string "agent_name"
    t.json "payload", default: {}, null: false
    t.string "dedup_key"
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.index ["actor_id"], name: "index_domain_events_on_actor_id"
    t.index ["dedup_key"], name: "index_domain_events_on_dedup_key", unique: true, where: "dedup_key IS NOT NULL"
    t.index ["event_type", "id"], name: "index_domain_events_on_event_type_and_id"
    t.index ["occurred_at"], name: "index_domain_events_on_occurred_at"
    t.index ["subject_type", "subject_id"], name: "index_domain_events_on_subject_type_and_subject_id"
  end

  create_table "inbound_webhooks", force: :cascade do |t|
    t.string "name", null: false
    t.string "token", null: false
    t.string "signing_secret"
    t.boolean "active", default: true, null: false
    t.integer "default_owner_id"
    t.integer "default_pipeline_id"
    t.integer "default_stage_id"
    t.json "default_tags", default: [], null: false
    t.boolean "create_deal", default: false, null: false
    t.boolean "create_activity", default: true, null: false
    t.integer "received_count", default: 0, null: false
    t.datetime "last_received_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "on_existing_contact", default: "blanks", null: false
    t.boolean "accept_legacy_signatures", default: false, null: false
    t.index ["active"], name: "index_inbound_webhooks_on_active"
    t.index ["default_owner_id"], name: "index_inbound_webhooks_on_default_owner_id"
    t.index ["default_pipeline_id"], name: "index_inbound_webhooks_on_default_pipeline_id"
    t.index ["default_stage_id"], name: "index_inbound_webhooks_on_default_stage_id"
    t.index ["token"], name: "index_inbound_webhooks_on_token", unique: true
  end

  create_table "installed_packs", force: :cascade do |t|
    t.string "name", null: false
    t.string "version", null: false
    t.text "description"
    t.text "source_note"
    t.datetime "installed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_installed_packs_on_name", unique: true
  end

  create_table "link_connections", force: :cascade do |t|
    t.string "public_id", null: false
    t.string "role", null: false
    t.string "peer_app", null: false
    t.string "peer_version", null: false
    t.string "peer_instance_id", null: false
    t.string "peer_origin", null: false
    t.string "peer_server_origin"
    t.boolean "peer_receives_push", default: true, null: false
    t.string "local_origin", null: false
    t.string "local_server_origin"
    t.boolean "local_receives_push", default: true, null: false
    t.string "status", default: "active", null: false
    t.string "status_reason"
    t.datetime "paused_at"
    t.datetime "revoked_at"
    t.string "inbound_token_digest"
    t.text "inbound_signing_secret_ciphertext"
    t.text "outbound_token_ciphertext"
    t.text "outbound_signing_secret_ciphertext"
    t.json "scopes_granted_to_peer", default: [], null: false
    t.json "scopes_granted_by_peer", default: [], null: false
    t.boolean "allow_private", default: false, null: false
    t.boolean "share_deal_value", default: false, null: false
    t.string "pull_cursor"
    t.datetime "last_pulled_at"
    t.text "last_error"
    t.datetime "last_error_at"
    t.integer "consecutive_dead_deliveries", default: 0, null: false
    t.boolean "peer_revoke_pending", default: false, null: false
    t.integer "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_link_connections_on_created_by_id"
    t.index ["inbound_token_digest"], name: "index_link_connections_on_inbound_token_digest", unique: true
    t.index ["peer_instance_id"], name: "index_link_connections_on_peer_instance_id"
    t.index ["public_id"], name: "index_link_connections_on_public_id", unique: true
    t.index ["status"], name: "index_link_connections_on_status"
  end

  create_table "link_identities", force: :cascade do |t|
    t.integer "singleton", default: 1, null: false
    t.string "instance_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["singleton"], name: "index_link_identities_on_singleton", unique: true
  end

  create_table "link_outbox_events", force: :cascade do |t|
    t.integer "link_connection_id", null: false
    t.string "event_id", null: false
    t.string "event_type", null: false
    t.string "subject_type"
    t.integer "subject_id"
    t.text "body", null: false
    t.datetime "occurred_at", null: false
    t.string "delivery_state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "next_attempt_at"
    t.datetime "delivered_at"
    t.integer "last_status"
    t.text "last_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["delivery_state"], name: "index_link_outbox_events_on_delivery_state"
    t.index ["event_id"], name: "index_link_outbox_events_on_event_id", unique: true
    t.index ["link_connection_id", "id"], name: "index_link_outbox_events_on_link_connection_id_and_id"
    t.index ["link_connection_id"], name: "index_link_outbox_events_on_link_connection_id"
  end

  create_table "link_pairing_codes", force: :cascade do |t|
    t.string "lookup", null: false
    t.string "code_digest", null: false
    t.json "scopes", default: [], null: false
    t.boolean "allow_private", default: false, null: false
    t.boolean "receives_push", default: true, null: false
    t.string "local_origin", null: false
    t.string "local_server_origin"
    t.datetime "expires_at", null: false
    t.datetime "used_at"
    t.datetime "voided_at"
    t.integer "failed_attempts", default: 0, null: false
    t.integer "link_connection_id"
    t.integer "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_link_pairing_codes_on_created_by_id"
    t.index ["link_connection_id"], name: "index_link_pairing_codes_on_link_connection_id"
    t.index ["lookup"], name: "index_link_pairing_codes_on_lookup", unique: true
  end

  create_table "link_received_events", force: :cascade do |t|
    t.integer "link_connection_id", null: false
    t.string "event_id", null: false
    t.string "event_type", null: false
    t.string "received_via", null: false
    t.text "body", null: false
    t.datetime "processed_at"
    t.string "outcome"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["link_connection_id", "event_id"], name: "index_link_received_events_on_link_connection_id_and_event_id", unique: true
    t.index ["link_connection_id"], name: "index_link_received_events_on_link_connection_id"
  end

  create_table "linked_records", force: :cascade do |t|
    t.integer "link_connection_id", null: false
    t.string "subject_type", null: false
    t.integer "subject_id", null: false
    t.string "remote_app", null: false
    t.string "remote_type", null: false
    t.string "remote_id", null: false
    t.string "remote_url", null: false
    t.string "remote_title"
    t.string "created_from", default: "local", null: false
    t.integer "created_by_id"
    t.json "preview"
    t.string "preview_state"
    t.datetime "preview_fetched_at"
    t.integer "preview_cache_seconds", default: 300, null: false
    t.datetime "preview_attempted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "status", default: "accepted", null: false
    t.index ["created_by_id"], name: "index_linked_records_on_created_by_id"
    t.index ["link_connection_id", "remote_type", "remote_id"], name: "index_linked_records_on_remote"
    t.index ["link_connection_id", "subject_type", "subject_id", "remote_type", "remote_id"], name: "index_linked_records_uniqueness", unique: true
    t.index ["link_connection_id"], name: "index_linked_records_on_link_connection_id"
    t.index ["subject_type", "subject_id"], name: "index_linked_records_on_subject_type_and_subject_id"
  end

  create_table "merged_records", force: :cascade do |t|
    t.string "record_type", null: false
    t.integer "merged_id", null: false
    t.integer "survivor_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "merged_id"], name: "index_merged_records_on_record_type_and_merged_id", unique: true
    t.index ["record_type", "survivor_id"], name: "index_merged_records_on_record_type_and_survivor_id"
  end

  create_table "message_templates", force: :cascade do |t|
    t.string "key", null: false
    t.string "name", null: false
    t.string "kind", null: false
    t.text "body", null: false
    t.string "pack_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "subject"
    t.datetime "archived_at"
    t.index ["archived_at"], name: "index_message_templates_on_archived_at"
    t.index ["key"], name: "index_message_templates_on_key", unique: true
  end

  create_table "pipelines", force: :cascade do |t|
    t.string "key", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "pack_name"
    t.datetime "archived_at"
    t.index ["key"], name: "index_pipelines_on_key", unique: true
  end

  create_table "saved_views", force: :cascade do |t|
    t.string "record_type", null: false
    t.string "key", null: false
    t.string "name", null: false
    t.json "filters", default: [], null: false
    t.json "sort", default: {}, null: false
    t.json "columns", default: [], null: false
    t.integer "position", default: 0, null: false
    t.integer "version", default: 1, null: false
    t.string "pack_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "group_by"
    t.integer "created_by_id"
    t.boolean "shared", default: false, null: false
    t.index ["created_by_id"], name: "index_saved_views_on_created_by_id"
    t.index ["record_type", "key"], name: "index_saved_views_on_record_type_and_key", unique: true
    t.index ["record_type", "position"], name: "index_saved_views_on_record_type_and_position"
  end

  create_table "schedule_runs", force: :cascade do |t|
    t.integer "task_schedule_id", null: false
    t.string "subject_type", null: false
    t.integer "subject_id", null: false
    t.integer "started_by_id"
    t.date "started_on", null: false
    t.datetime "stopped_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["started_by_id"], name: "index_schedule_runs_on_started_by_id"
    t.index ["subject_type", "subject_id"], name: "index_schedule_runs_on_subject"
    t.index ["task_schedule_id"], name: "index_schedule_runs_on_task_schedule_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "secret_digest", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "stages", force: :cascade do |t|
    t.integer "pipeline_id", null: false
    t.string "key", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "hidden", default: false, null: false
    t.integer "rotting_days"
    t.integer "probability"
    t.index ["pipeline_id", "key"], name: "index_stages_on_pipeline_id_and_key", unique: true
    t.index ["pipeline_id", "position"], name: "index_stages_on_pipeline_id_and_position"
  end

  create_table "taggings", force: :cascade do |t|
    t.integer "tag_id", null: false
    t.string "taggable_type", null: false
    t.integer "taggable_id", null: false
    t.datetime "created_at", null: false
    t.index ["tag_id", "taggable_type", "taggable_id"], name: "index_taggings_on_tag_id_and_taggable_type_and_taggable_id", unique: true
    t.index ["tag_id"], name: "index_taggings_on_tag_id"
    t.index ["taggable_type", "taggable_id"], name: "index_taggings_on_taggable_type_and_taggable_id"
  end

  create_table "tags", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_tags_on_name", unique: true
  end

  create_table "task_schedules", force: :cascade do |t|
    t.string "key", null: false
    t.string "name", null: false
    t.string "start_trigger", default: "manual", null: false
    t.json "steps", default: [], null: false
    t.string "pack_name"
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_task_schedules_on_key", unique: true
    t.index ["start_trigger", "archived_at"], name: "index_task_schedules_on_start_trigger_and_archived_at"
  end

  create_table "tasks", force: :cascade do |t|
    t.string "title", null: false
    t.date "due_on", null: false
    t.integer "owner_id", null: false
    t.string "subject_type"
    t.integer "subject_id"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "schedule_run_id"
    t.string "template_key"
    t.text "notes"
    t.string "due_time"
    t.index ["completed_at", "due_on"], name: "index_tasks_on_completed_at_and_due_on"
    t.index ["owner_id"], name: "index_tasks_on_owner_id"
    t.index ["schedule_run_id"], name: "index_tasks_on_schedule_run_id"
    t.index ["subject_type", "subject_id", "completed_at"], name: "index_tasks_on_subject_type_and_subject_id_and_completed_at"
  end

  create_table "users", force: :cascade do |t|
    t.string "name", null: false
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.string "role", default: "member", null: false
    t.datetime "deactivated_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "calendar_token", null: false
    t.index ["calendar_token"], name: "index_users_on_calendar_token", unique: true
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
  end

  create_table "webhook_deliveries", force: :cascade do |t|
    t.integer "webhook_id", null: false
    t.integer "domain_event_id"
    t.string "event_id", null: false
    t.string "event_type", null: false
    t.json "payload", default: {}, null: false
    t.string "status", default: "pending", null: false
    t.integer "attempt_count", default: 0, null: false
    t.integer "response_code"
    t.text "response_body"
    t.text "error_message"
    t.integer "duration_ms"
    t.datetime "delivered_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["domain_event_id"], name: "index_webhook_deliveries_on_domain_event_id"
    t.index ["status"], name: "index_webhook_deliveries_on_status"
    t.index ["webhook_id", "created_at"], name: "index_webhook_deliveries_on_webhook_id_and_created_at"
    t.index ["webhook_id"], name: "index_webhook_deliveries_on_webhook_id"
  end

  create_table "webhooks", force: :cascade do |t|
    t.string "name", null: false
    t.string "url", null: false
    t.string "secret", null: false
    t.json "event_types", default: [], null: false
    t.boolean "active", default: true, null: false
    t.integer "created_by_id"
    t.datetime "last_delivered_at"
    t.integer "last_status_code"
    t.text "last_error"
    t.integer "consecutive_failures", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active"], name: "index_webhooks_on_active"
    t.index ["created_by_id"], name: "index_webhooks_on_created_by_id"
  end

  create_table "workspace_settings", force: :cascade do |t|
    t.string "key", null: false
    t.text "value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_workspace_settings_on_key", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "activities", "users"
  add_foreign_key "api_idempotency_keys", "api_tokens"
  add_foreign_key "api_tokens", "users"
  add_foreign_key "companies", "users", column: "owner_id", on_delete: :nullify
  add_foreign_key "contacts", "companies", on_delete: :nullify
  add_foreign_key "contacts", "users", column: "owner_id", on_delete: :nullify
  add_foreign_key "deal_stage_changes", "deals"
  add_foreign_key "deal_stage_changes", "stages", column: "from_stage_id"
  add_foreign_key "deal_stage_changes", "stages", column: "to_stage_id"
  add_foreign_key "deal_stage_changes", "users", column: "changed_by_id"
  add_foreign_key "deals", "companies", on_delete: :nullify
  add_foreign_key "deals", "contacts", on_delete: :nullify
  add_foreign_key "deals", "inbound_webhooks", on_delete: :nullify
  add_foreign_key "deals", "pipelines"
  add_foreign_key "deals", "stages"
  add_foreign_key "deals", "users", column: "owner_id"
  add_foreign_key "dismissed_duplicates", "users", column: "dismissed_by_id"
  add_foreign_key "domain_events", "users", column: "actor_id", on_delete: :nullify
  add_foreign_key "inbound_webhooks", "pipelines", column: "default_pipeline_id", on_delete: :nullify
  add_foreign_key "inbound_webhooks", "stages", column: "default_stage_id", on_delete: :nullify
  add_foreign_key "inbound_webhooks", "users", column: "default_owner_id", on_delete: :nullify
  add_foreign_key "link_connections", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "link_outbox_events", "link_connections", on_delete: :cascade
  add_foreign_key "link_pairing_codes", "link_connections", on_delete: :nullify
  add_foreign_key "link_pairing_codes", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "link_received_events", "link_connections", on_delete: :cascade
  add_foreign_key "linked_records", "link_connections", on_delete: :cascade
  add_foreign_key "linked_records", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "saved_views", "users", column: "created_by_id"
  add_foreign_key "schedule_runs", "task_schedules"
  add_foreign_key "schedule_runs", "users", column: "started_by_id"
  add_foreign_key "sessions", "users"
  add_foreign_key "stages", "pipelines"
  add_foreign_key "taggings", "tags"
  add_foreign_key "tasks", "schedule_runs"
  add_foreign_key "tasks", "users", column: "owner_id"
  add_foreign_key "webhook_deliveries", "domain_events", on_delete: :nullify
  add_foreign_key "webhook_deliveries", "webhooks", on_delete: :cascade
  add_foreign_key "webhooks", "users", column: "created_by_id", on_delete: :nullify

  # Virtual tables defined in this database.
  # Note that virtual tables may not work with other database engines. Be careful if changing database.
  create_virtual_table "search_entries", "fts5", ["record_type UNINDEXED", "record_id UNINDEXED", "title", "body", "keys", "tokenize = 'unicode61 remove_diacritics 2'"]
end
