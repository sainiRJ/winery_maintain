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

ActiveRecord::Schema[8.0].define(version: 2025_11_21_100016) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  # Custom types defined in this database.
  # Note that some types may not work with other database engines. Be careful if changing database.
  create_enum "assessment_status", ["ok", "attention", "urgent"]
  create_enum "issue_status", ["open", "resolved", "superseded"]
  create_enum "severity", ["low", "attention", "urgent"]
  create_enum "status", ["ok", "attention", "urgent"]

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

  create_table "additives", force: :cascade do |t|
    t.bigint "work_order_id", null: false
    t.string "additive_type"
    t.string "additive_unit"
    t.float "additive_amount"
    t.string "status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["work_order_id"], name: "index_additives_on_work_order_id"
  end

  create_table "assessment_issues", force: :cascade do |t|
    t.bigint "assessment_id", null: false
    t.text "description", null: false
    t.enum "issue_status", default: "open", null: false, enum_type: "issue_status"
    t.enum "severity", null: false, enum_type: "severity"
    t.datetime "resolved_at"
    t.text "resolution_reason"
    t.text "resolution_evidence"
    t.bigint "created_by_assessment_id", null: false
    t.bigint "resolved_by_assessment_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assessment_id"], name: "index_assessment_issues_on_assessment_id"
    t.index ["created_at"], name: "index_assessment_issues_on_created_at"
    t.index ["created_by_assessment_id"], name: "index_assessment_issues_on_created_by_assessment_id"
    t.index ["issue_status"], name: "index_assessment_issues_on_issue_status"
    t.index ["resolved_by_assessment_id"], name: "index_assessment_issues_on_resolved_by_assessment_id"
    t.index ["severity"], name: "index_assessment_issues_on_severity"
  end

  create_table "assessments", force: :cascade do |t|
    t.string "assessable_type", null: false
    t.bigint "assessable_id", null: false
    t.text "content", null: false
    t.enum "status", default: "ok", null: false, enum_type: "assessment_status"
    t.datetime "assessed_at", null: false
    t.bigint "previous_assessment_id"
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assessable_type", "assessable_id"], name: "index_assessments_on_assessable"
    t.index ["assessed_at"], name: "index_assessments_on_assessed_at"
    t.index ["previous_assessment_id"], name: "index_assessments_on_previous_assessment_id"
    t.index ["status"], name: "index_assessments_on_status"
    t.index ["user_id"], name: "index_assessments_on_user_id"
  end

  create_table "blending_draft_attachments", force: :cascade do |t|
    t.bigint "blending_draft_id", null: false
    t.string "file_type", null: false
    t.string "caption"
    t.integer "version", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "file_url"
    t.string "original_filename"
    t.integer "file_size"
    t.string "content_type"
    t.index ["blending_draft_id", "file_type"], name: "idx_on_blending_draft_id_file_type_9a6ab2ffeb"
    t.index ["blending_draft_id"], name: "index_blending_draft_attachments_on_blending_draft_id"
  end

  create_table "blending_draft_destination_vessels", force: :cascade do |t|
    t.bigint "blending_draft_id", null: false
    t.bigint "vessel_id", null: false
    t.decimal "blend_amount_liters", precision: 10, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blending_draft_id", "vessel_id"], name: "idx_blending_draft_destination_vessels_unique", unique: true
    t.index ["blending_draft_id"], name: "index_blending_draft_destination_vessels_on_blending_draft_id"
    t.index ["vessel_id"], name: "index_blending_draft_destination_vessels_on_vessel_id"
  end

  create_table "blending_draft_source_batches", force: :cascade do |t|
    t.bigint "blending_draft_id", null: false
    t.bigint "wine_batch_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blending_draft_id", "wine_batch_id"], name: "idx_blending_draft_source_batches_unique", unique: true
    t.index ["blending_draft_id"], name: "index_blending_draft_source_batches_on_blending_draft_id"
    t.index ["wine_batch_id"], name: "index_blending_draft_source_batches_on_wine_batch_id"
  end

  create_table "blending_draft_source_vessels", force: :cascade do |t|
    t.bigint "blending_draft_id", null: false
    t.bigint "vessel_id", null: false
    t.decimal "blend_amount_liters", precision: 10, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blending_draft_id", "vessel_id"], name: "idx_blending_draft_source_vessels_unique", unique: true
    t.index ["blending_draft_id"], name: "index_blending_draft_source_vessels_on_blending_draft_id"
    t.index ["vessel_id"], name: "index_blending_draft_source_vessels_on_vessel_id"
  end

  create_table "blending_draft_trial_options", force: :cascade do |t|
    t.bigint "blending_draft_id", null: false
    t.integer "option_number", null: false
    t.text "notes"
    t.boolean "selected_option", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blending_draft_id", "option_number"], name: "idx_blending_draft_trial_options_unique", unique: true
    t.index ["blending_draft_id"], name: "index_blending_draft_trial_options_on_blending_draft_id"
  end

  create_table "blending_draft_trial_percentages", force: :cascade do |t|
    t.bigint "blending_draft_trial_option_id", null: false
    t.bigint "wine_batch_id", null: false
    t.decimal "percentage", precision: 5, scale: 2, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blending_draft_trial_option_id", "wine_batch_id"], name: "idx_blending_draft_trial_percentages_unique", unique: true
    t.index ["blending_draft_trial_option_id"], name: "idx_on_blending_draft_trial_option_id_32e08f2293"
    t.index ["wine_batch_id"], name: "index_blending_draft_trial_percentages_on_wine_batch_id"
  end

  create_table "blending_drafts", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "user_id", null: false
    t.string "new_blend_name"
    t.string "new_blend_vintage"
    t.bigint "wine_profile_id"
    t.datetime "blend_date_time"
    t.string "new_state"
    t.text "notes"
    t.decimal "target_volume_liters", precision: 10, scale: 2
    t.integer "current_step", default: 1, null: false
    t.boolean "is_draft", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["is_draft"], name: "index_blending_drafts_on_is_draft"
    t.index ["team_id"], name: "index_blending_drafts_on_team_id"
    t.index ["user_id"], name: "index_blending_drafts_on_user_id"
    t.index ["wine_profile_id"], name: "index_blending_drafts_on_wine_profile_id"
  end

  create_table "blending_event_batches", force: :cascade do |t|
    t.bigint "blending_event_id", null: false
    t.bigint "wine_batch_id", null: false
    t.decimal "source_volume_liters", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blending_event_id", "wine_batch_id"], name: "idx_blending_event_batches_unique_batch", unique: true
    t.index ["blending_event_id"], name: "index_blending_event_batches_on_blending_event_id"
    t.index ["wine_batch_id"], name: "index_blending_event_batches_on_wine_batch_id"
  end

  create_table "blending_events", force: :cascade do |t|
    t.bigint "wine_batch_id", null: false
    t.decimal "output_liters", null: false
    t.datetime "blended_at", null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id"], name: "index_blending_events_on_user_id"
    t.index ["wine_batch_id"], name: "index_blending_events_on_wine_batch_id"
  end

  create_table "bottling_containers", force: :cascade do |t|
    t.bigint "bottling_event_id", null: false
    t.bigint "wine_batch_id", null: false
    t.string "container_type", null: false
    t.decimal "size", null: false
    t.string "size_unit", null: false
    t.decimal "total_volume_liters", null: false
    t.string "volume_unit", default: "liters", null: false
    t.integer "quantity", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bottling_event_id"], name: "index_bottling_containers_on_bottling_event_id"
    t.index ["wine_batch_id"], name: "index_bottling_containers_on_wine_batch_id"
  end

  create_table "bottling_event_vessels", force: :cascade do |t|
    t.bigint "bottling_event_id", null: false
    t.bigint "vessel_id", null: false
    t.bigint "wine_batch_id", null: false
    t.decimal "bottling_volume_liters", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bottling_event_id"], name: "index_bottling_event_vessels_on_bottling_event_id"
    t.index ["vessel_id"], name: "index_bottling_event_vessels_on_vessel_id"
    t.index ["wine_batch_id"], name: "index_bottling_event_vessels_on_wine_batch_id"
  end

  create_table "bottling_event_wine_batches", force: :cascade do |t|
    t.bigint "bottling_event_id", null: false
    t.bigint "wine_batch_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bottling_event_id", "wine_batch_id"], name: "idx_on_bottling_event_id_wine_batch_id_fda7eabb17", unique: true
    t.index ["bottling_event_id"], name: "index_bottling_event_wine_batches_on_bottling_event_id"
    t.index ["wine_batch_id"], name: "index_bottling_event_wine_batches_on_wine_batch_id"
  end

  create_table "bottling_events", force: :cascade do |t|
    t.bigint "wine_batch_id"
    t.bigint "bottling_lot_id", null: false
    t.datetime "bottled_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.decimal "volume_loss", precision: 10, scale: 2, default: "0.0"
    t.text "notes"
    t.index ["bottling_lot_id"], name: "index_bottling_events_on_bottling_lot_id"
    t.index ["user_id"], name: "index_bottling_events_on_user_id"
  end

  create_table "bottling_lots", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.string "name", null: false
    t.integer "bottle_capacity_ml", null: false
    t.integer "bottle_count", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "wine_profile_id"
    t.index ["team_id", "name"], name: "index_bottling_lots_on_team_id_and_name", unique: true
    t.index ["team_id"], name: "index_bottling_lots_on_team_id"
    t.index ["wine_profile_id"], name: "index_bottling_lots_on_wine_profile_id"
  end

  create_table "chat_messages", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.string "type", null: false
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "tools", default: [], null: false
    t.boolean "has_image", default: false, null: false
    t.index ["chat_id"], name: "index_chat_messages_on_chat_id"
    t.index ["has_image"], name: "index_chat_messages_on_has_image"
    t.index ["type"], name: "index_chat_messages_on_type"
  end

  create_table "chats", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.text "system_prompt", null: false
    t.string "title"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "team_id", null: false
    t.bigint "wine_batch_id"
    t.bigint "vineyard_block_id"
    t.bigint "vessel_id"
    t.bigint "blending_draft_id"
    t.index ["blending_draft_id"], name: "index_chats_on_blending_draft_id"
    t.index ["team_id"], name: "index_chats_on_team_id"
    t.index ["user_id"], name: "index_chats_on_user_id"
    t.index ["vessel_id"], name: "index_chats_on_vessel_id"
    t.index ["vineyard_block_id"], name: "index_chats_on_vineyard_block_id"
    t.index ["wine_batch_id"], name: "index_chats_on_wine_batch_id"
  end

  create_table "identities", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "provider", null: false
    t.string "uid", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["provider", "uid"], name: "index_identities_on_provider_and_uid", unique: true
    t.index ["user_id"], name: "index_identities_on_user_id"
  end

  create_table "intake_event_vessels", force: :cascade do |t|
    t.bigint "intake_event_id", null: false
    t.bigint "vessel_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "utilized_quantity_liters", precision: 10, scale: 2
    t.index ["intake_event_id", "vessel_id"], name: "index_intake_event_vessels_on_intake_event_id_and_vessel_id", unique: true
    t.index ["intake_event_id"], name: "index_intake_event_vessels_on_intake_event_id"
    t.index ["vessel_id"], name: "index_intake_event_vessels_on_vessel_id"
  end

  create_table "intake_event_vineyard_blocks", force: :cascade do |t|
    t.bigint "intake_event_id", null: false
    t.bigint "vineyard_block_id", null: false
    t.decimal "percentage_quantity", precision: 10, scale: 2
    t.decimal "berry_weight", precision: 10, scale: 2
    t.decimal "cluster_weight", precision: 10, scale: 2
    t.text "fruit_condition"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["intake_event_id", "vineyard_block_id"], name: "index_intake_event_vineyard_blocks_unique", unique: true
    t.index ["intake_event_id"], name: "index_intake_event_vineyard_blocks_on_intake_event_id"
    t.index ["vineyard_block_id"], name: "index_intake_event_vineyard_blocks_on_vineyard_block_id"
  end

  create_table "intake_events", force: :cascade do |t|
    t.bigint "vineyard_block_id"
    t.bigint "wine_batch_id", null: false
    t.integer "vintage_year", null: false
    t.decimal "quantity_kg", null: false
    t.decimal "quantity_liters"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.datetime "intake_at", null: false
    t.decimal "berry_weight", precision: 10, scale: 2
    t.decimal "cluster_weight", precision: 10, scale: 2
    t.string "fruit_condition"
    t.decimal "total_juice_quantity", precision: 10, scale: 2
    t.decimal "free_run_juice_quantity", precision: 10, scale: 2
    t.index ["user_id"], name: "index_intake_events_on_user_id"
    t.index ["vineyard_block_id"], name: "index_intake_events_on_vineyard_block_id"
    t.index ["wine_batch_id"], name: "index_intake_events_on_wine_batch_id"
  end

  create_table "measurements", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "user_id", null: false
    t.bigint "work_order_id"
    t.jsonb "measurements", default: {}, null: false
    t.datetime "measured_at", null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "measurable_type"
    t.bigint "measurable_id"
    t.index ["measurable_type", "measurable_id", "measured_at"], name: "idx_on_measurable_type_measurable_id_measured_at_06aa19fafb"
    t.index ["measurable_type", "measurable_id"], name: "index_measurements_on_measurable"
    t.index ["measured_at"], name: "index_measurements_on_measured_at"
    t.index ["team_id", "updated_at"], name: "index_measurements_on_team_id_and_updated_at"
    t.index ["team_id"], name: "index_measurements_on_team_id"
    t.index ["user_id"], name: "index_measurements_on_user_id"
    t.index ["work_order_id"], name: "index_measurements_on_work_order_id"
  end

  create_table "sensory_evaluation_attachments", force: :cascade do |t|
    t.bigint "sensory_evaluation_id", null: false
    t.string "file_type", null: false
    t.string "caption"
    t.integer "version", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["sensory_evaluation_id", "file_type"], name: "idx_on_sensory_evaluation_id_file_type_9b1c4c6aa7"
    t.index ["sensory_evaluation_id"], name: "index_sensory_evaluation_attachments_on_sensory_evaluation_id"
  end

  create_table "sensory_evaluations", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "user_id", null: false
    t.bigint "work_order_id"
    t.string "evaluable_type", null: false
    t.bigint "evaluable_id", null: false
    t.datetime "evaluated_at", null: false
    t.text "notes"
    t.jsonb "evaluations", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["evaluable_type", "evaluable_id"], name: "index_sensory_evaluations_on_evaluable_type_and_evaluable_id"
    t.index ["evaluated_at"], name: "index_sensory_evaluations_on_evaluated_at"
    t.index ["team_id"], name: "index_sensory_evaluations_on_team_id"
    t.index ["user_id"], name: "index_sensory_evaluations_on_user_id"
    t.index ["work_order_id"], name: "index_sensory_evaluations_on_work_order_id"
  end

  create_table "team_configs", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.text "wine_batch_chat_system_prompt_override"
    t.text "wine_batch_assessment_system_prompt_override"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "timezone", default: "Eastern Time (US & Canada)", null: false
    t.text "vineyard_block_chat_system_prompt_override"
    t.text "vineyard_block_assessment_system_prompt_override"
    t.string "subscription_id"
    t.string "stripe_customer_id"
    t.string "subscription_status", default: "unsubscribed", null: false
    t.index ["team_id"], name: "index_team_configs_on_team_id", unique: true
  end

  create_table "team_invitations", force: :cascade do |t|
    t.string "name"
    t.string "email"
    t.string "role"
    t.bigint "team_id", null: false
    t.string "status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id"], name: "index_team_invitations_on_team_id"
  end

  create_table "team_memberships", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "user_id", null: false
    t.string "role", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id"], name: "index_team_memberships_on_team_id"
    t.index ["user_id"], name: "index_team_memberships_on_user_id"
  end

  create_table "team_profiles", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.jsonb "profile_data", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["profile_data"], name: "index_team_profiles_on_profile_data", using: :gin
    t.index ["team_id"], name: "index_team_profiles_on_team_id"
    t.check_constraint "jsonb_typeof(profile_data) = 'object'::text", name: "check_profile_data_is_object"
    t.unique_constraint ["team_id"]
  end

  create_table "teams", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "transfer_event_vessels", force: :cascade do |t|
    t.bigint "transfer_event_id", null: false
    t.bigint "vessel_id", null: false
    t.string "role", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "transfer_volume_liters", precision: 10, scale: 2
    t.bigint "wine_batch_id"
    t.index ["transfer_event_id", "vessel_id", "role"], name: "idx_transfer_event_vessels_unique_vessel_role", unique: true
    t.index ["transfer_event_id"], name: "index_transfer_event_vessels_on_transfer_event_id"
    t.index ["vessel_id"], name: "index_transfer_event_vessels_on_vessel_id"
    t.index ["wine_batch_id"], name: "index_transfer_event_vessels_on_wine_batch_id"
  end

  create_table "transfer_event_wine_batches", force: :cascade do |t|
    t.bigint "transfer_event_id", null: false
    t.bigint "wine_batch_id", null: false
    t.string "old_state", null: false
    t.string "new_state", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["transfer_event_id", "wine_batch_id"], name: "idx_transfer_event_wine_batches_unique", unique: true
    t.index ["transfer_event_id"], name: "index_transfer_event_wine_batches_on_transfer_event_id"
    t.index ["wine_batch_id"], name: "index_transfer_event_wine_batches_on_wine_batch_id"
  end

  create_table "transfer_events", force: :cascade do |t|
    t.bigint "wine_batch_id"
    t.string "old_wine_batch_state"
    t.string "new_wine_batch_state"
    t.datetime "transferred_at", null: false
    t.decimal "input_liters", null: false
    t.decimal "output_liters", null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.float "press_juice"
    t.float "free_run_juice"
    t.string "transfer_type"
    t.string "fill_strategy", default: "sequential"
    t.decimal "volume_loss", precision: 10, scale: 2
    t.index ["user_id"], name: "index_transfer_events_on_user_id"
    t.index ["wine_batch_id", "updated_at"], name: "index_transfer_events_on_wine_batch_id_and_updated_at"
    t.index ["wine_batch_id"], name: "index_transfer_events_on_wine_batch_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", null: false
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
  end

  create_table "vessels", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "current_wine_batch_id"
    t.string "name", null: false
    t.string "vessel_type", null: false
    t.decimal "capacity_liters", null: false
    t.string "location"
    t.text "additional_notes"
    t.jsonb "properties", default: {}, null: false
    t.boolean "can_ferment", default: false, null: false
    t.boolean "can_age", default: false, null: false
    t.boolean "can_blend", default: false, null: false
    t.boolean "can_store", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "current_utilization_liters", precision: 10, scale: 2
    t.index ["current_utilization_liters"], name: "index_vessels_on_current_utilization_liters"
    t.index ["current_wine_batch_id"], name: "index_vessels_on_current_wine_batch_id"
    t.index ["team_id", "name"], name: "index_vessels_on_team_id_and_name", unique: true
    t.index ["team_id"], name: "index_vessels_on_team_id"
  end

  create_table "vineyard_blocks", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.string "name", null: false
    t.string "variety"
    t.string "grower"
    t.string "vine_spacing"
    t.string "trellis_system"
    t.string "sub_ava"
    t.string "micro_ava"
    t.string "soil_type"
    t.string "average_vigor"
    t.text "additional_notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "zipcode"
    t.jsonb "assessment_json", default: {}
    t.jsonb "assessment", default: {}
    t.string "rootstock"
    t.string "vineyard_age"
    t.string "vine_clone"
    t.index ["team_id", "name"], name: "index_vineyard_blocks_on_team_id_and_name", unique: true
    t.index ["team_id"], name: "index_vineyard_blocks_on_team_id"
  end

  create_table "wine_batch_split_batches", force: :cascade do |t|
    t.bigint "wine_batch_split_id", null: false
    t.bigint "wine_batch_id"
    t.string "name", null: false
    t.decimal "volume_liters", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["wine_batch_id"], name: "index_wine_batch_split_batches_on_wine_batch_id"
    t.index ["wine_batch_split_id", "wine_batch_id"], name: "idx_wine_batch_split_batches_unique", unique: true, where: "(wine_batch_id IS NOT NULL)"
    t.index ["wine_batch_split_id"], name: "index_wine_batch_split_batches_on_wine_batch_split_id"
  end

  create_table "wine_batch_split_vessels", force: :cascade do |t|
    t.bigint "wine_batch_split_batch_id", null: false
    t.bigint "vessel_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["vessel_id"], name: "index_wine_batch_split_vessels_on_vessel_id"
    t.index ["wine_batch_split_batch_id", "vessel_id"], name: "idx_wine_batch_split_vessels_unique", unique: true
    t.index ["wine_batch_split_batch_id"], name: "index_wine_batch_split_vessels_on_wine_batch_split_batch_id"
  end

  create_table "wine_batch_splits", force: :cascade do |t|
    t.bigint "source_wine_batch_id", null: false
    t.bigint "user_id", null: false
    t.datetime "split_at"
    t.string "new_state"
    t.text "reason"
    t.decimal "total_volume_liters", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "is_draft", default: false, null: false
    t.decimal "volume_loss"
    t.index ["source_wine_batch_id", "is_draft"], name: "idx_wine_batch_splits_draft_unique", unique: true, where: "(is_draft = true)"
    t.index ["source_wine_batch_id"], name: "index_wine_batch_splits_on_source_wine_batch_id"
    t.index ["user_id"], name: "index_wine_batch_splits_on_user_id"
  end

  create_table "wine_batches", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.string "state", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "wine_profile_id"
    t.decimal "current_volume_liters", default: "0.0", null: false
    t.integer "source_wine_batch_id"
    t.index ["team_id", "name"], name: "index_wine_batches_on_team_id_and_name", unique: true
    t.index ["team_id", "updated_at"], name: "index_wine_batches_on_team_id_and_updated_at"
    t.index ["team_id"], name: "index_wine_batches_on_team_id"
    t.index ["wine_profile_id"], name: "index_wine_batches_on_wine_profile_id"
  end

  create_table "wine_profiles", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.string "name", null: false
    t.text "description"
    t.decimal "target_alcohol_percentage", null: false
    t.decimal "target_ph", null: false
    t.decimal "target_total_acidity_g_per_l"
    t.decimal "target_residual_sugar_g_per_l"
    t.string "target_tannin_level"
    t.string "target_body"
    t.string "target_oak_influence"
    t.integer "target_aging_months"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "target_case_production"
    t.index ["team_id", "name"], name: "index_wine_profiles_on_team_id_and_name", unique: true
    t.index ["team_id"], name: "index_wine_profiles_on_team_id"
  end

  create_table "work_order_attachments", force: :cascade do |t|
    t.bigint "work_order_id", null: false
    t.string "file_type"
    t.string "caption"
    t.integer "version"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["file_type"], name: "index_work_order_attachments_on_file_type"
    t.index ["work_order_id", "file_type"], name: "index_work_order_attachments_on_work_order_id_and_file_type"
    t.index ["work_order_id"], name: "index_work_order_attachments_on_work_order_id"
  end

  create_table "work_order_transfer_details", force: :cascade do |t|
    t.bigint "work_order_id", null: false
    t.string "transfer_type", null: false
    t.string "fill_strategy", null: false
    t.decimal "total_input_volume_liters", precision: 10, scale: 2, null: false
    t.decimal "total_output_volume_liters", precision: 10, scale: 2, null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "volume_loss", precision: 10, scale: 2
    t.index ["transfer_type"], name: "index_work_order_transfer_details_on_transfer_type"
    t.index ["work_order_id"], name: "index_work_order_transfer_details_on_work_order_id"
  end

  create_table "work_order_transfer_vessels", force: :cascade do |t|
    t.bigint "work_order_id", null: false
    t.bigint "vessel_id", null: false
    t.bigint "wine_batch_id"
    t.string "role", null: false
    t.decimal "volume_liters", precision: 10, scale: 2, null: false
    t.boolean "is_completed", default: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "final_utilization", precision: 10, scale: 2
    t.index ["role"], name: "index_work_order_transfer_vessels_on_role"
    t.index ["vessel_id"], name: "index_work_order_transfer_vessels_on_vessel_id"
    t.index ["wine_batch_id"], name: "index_work_order_transfer_vessels_on_wine_batch_id"
    t.index ["work_order_id", "vessel_id", "role"], name: "idx_work_order_transfer_vessels_unique", unique: true
    t.index ["work_order_id"], name: "index_work_order_transfer_vessels_on_work_order_id"
  end

  create_table "work_order_wine_batches", force: :cascade do |t|
    t.bigint "work_order_id", null: false
    t.bigint "wine_batch_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "old_state"
    t.string "future_state"
    t.index ["wine_batch_id"], name: "index_work_order_wine_batches_on_wine_batch_id"
    t.index ["work_order_id", "wine_batch_id"], name: "idx_work_order_wine_batches_unique", unique: true
    t.index ["work_order_id"], name: "index_work_order_wine_batches_on_work_order_id"
  end

  create_table "work_orders", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.string "type", null: false
    t.string "title", null: false
    t.text "description", null: false
    t.datetime "target_date", null: false
    t.string "status", null: false
    t.string "workable_type"
    t.bigint "workable_id"
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "creator_id", null: false
    t.bigint "completer_id"
    t.bigint "assignee_id"
    t.datetime "completion_date"
    t.text "completion_notes"
    t.string "completion_notes_status"
    t.datetime "completion_notes_expires_at"
    t.index ["assignee_id"], name: "index_work_orders_on_assignee_id"
    t.index ["completer_id"], name: "index_work_orders_on_completer_id"
    t.index ["completion_date"], name: "index_work_orders_on_completion_date"
    t.index ["completion_notes_expires_at"], name: "index_work_orders_on_completion_notes_expires_at"
    t.index ["completion_notes_status"], name: "index_work_orders_on_completion_notes_status"
    t.index ["creator_id"], name: "index_work_orders_on_creator_id"
    t.index ["status"], name: "index_work_orders_on_status"
    t.index ["target_date"], name: "index_work_orders_on_target_date"
    t.index ["team_id", "updated_at"], name: "index_work_orders_on_team_id_and_updated_at"
    t.index ["team_id"], name: "index_work_orders_on_team_id"
    t.index ["type"], name: "index_work_orders_on_type"
    t.index ["workable_type", "workable_id", "status"], name: "index_work_orders_on_workable_type_and_workable_id_and_status"
    t.index ["workable_type", "workable_id"], name: "index_work_orders_on_workable"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "additives", "work_orders"
  add_foreign_key "assessment_issues", "assessments"
  add_foreign_key "assessment_issues", "assessments", column: "created_by_assessment_id"
  add_foreign_key "assessment_issues", "assessments", column: "resolved_by_assessment_id"
  add_foreign_key "assessments", "assessments", column: "previous_assessment_id"
  add_foreign_key "assessments", "users"
  add_foreign_key "blending_draft_attachments", "blending_drafts"
  add_foreign_key "blending_draft_destination_vessels", "blending_drafts"
  add_foreign_key "blending_draft_destination_vessels", "vessels"
  add_foreign_key "blending_draft_source_batches", "blending_drafts"
  add_foreign_key "blending_draft_source_batches", "wine_batches"
  add_foreign_key "blending_draft_source_vessels", "blending_drafts"
  add_foreign_key "blending_draft_source_vessels", "vessels"
  add_foreign_key "blending_draft_trial_options", "blending_drafts"
  add_foreign_key "blending_draft_trial_percentages", "blending_draft_trial_options"
  add_foreign_key "blending_draft_trial_percentages", "wine_batches"
  add_foreign_key "blending_drafts", "teams"
  add_foreign_key "blending_drafts", "users"
  add_foreign_key "blending_drafts", "wine_profiles"
  add_foreign_key "blending_event_batches", "blending_events"
  add_foreign_key "blending_event_batches", "wine_batches"
  add_foreign_key "blending_events", "users"
  add_foreign_key "blending_events", "wine_batches"
  add_foreign_key "bottling_containers", "bottling_events"
  add_foreign_key "bottling_containers", "wine_batches"
  add_foreign_key "bottling_event_vessels", "bottling_events"
  add_foreign_key "bottling_event_vessels", "vessels"
  add_foreign_key "bottling_event_vessels", "wine_batches"
  add_foreign_key "bottling_event_wine_batches", "bottling_events"
  add_foreign_key "bottling_event_wine_batches", "wine_batches"
  add_foreign_key "bottling_events", "bottling_lots"
  add_foreign_key "bottling_events", "users"
  add_foreign_key "bottling_events", "wine_batches"
  add_foreign_key "bottling_lots", "teams"
  add_foreign_key "bottling_lots", "wine_profiles"
  add_foreign_key "chat_messages", "chats"
  add_foreign_key "chats", "blending_drafts"
  add_foreign_key "chats", "teams"
  add_foreign_key "chats", "users"
  add_foreign_key "chats", "vessels"
  add_foreign_key "chats", "vineyard_blocks"
  add_foreign_key "chats", "wine_batches"
  add_foreign_key "identities", "users"
  add_foreign_key "intake_event_vessels", "intake_events"
  add_foreign_key "intake_event_vessels", "vessels"
  add_foreign_key "intake_event_vineyard_blocks", "intake_events"
  add_foreign_key "intake_event_vineyard_blocks", "vineyard_blocks"
  add_foreign_key "intake_events", "users"
  add_foreign_key "intake_events", "vineyard_blocks"
  add_foreign_key "intake_events", "wine_batches"
  add_foreign_key "measurements", "teams"
  add_foreign_key "measurements", "users"
  add_foreign_key "measurements", "work_orders"
  add_foreign_key "sensory_evaluation_attachments", "sensory_evaluations"
  add_foreign_key "sensory_evaluations", "teams"
  add_foreign_key "sensory_evaluations", "users"
  add_foreign_key "sensory_evaluations", "work_orders"
  add_foreign_key "team_configs", "teams"
  add_foreign_key "team_invitations", "teams"
  add_foreign_key "team_memberships", "teams"
  add_foreign_key "team_memberships", "users"
  add_foreign_key "team_profiles", "teams"
  add_foreign_key "transfer_event_vessels", "transfer_events"
  add_foreign_key "transfer_event_vessels", "vessels"
  add_foreign_key "transfer_event_vessels", "wine_batches"
  add_foreign_key "transfer_event_wine_batches", "transfer_events"
  add_foreign_key "transfer_event_wine_batches", "wine_batches"
  add_foreign_key "transfer_events", "users"
  add_foreign_key "transfer_events", "wine_batches"
  add_foreign_key "vessels", "teams"
  add_foreign_key "vessels", "wine_batches", column: "current_wine_batch_id"
  add_foreign_key "vineyard_blocks", "teams"
  add_foreign_key "wine_batch_split_batches", "wine_batch_splits"
  add_foreign_key "wine_batch_split_batches", "wine_batches"
  add_foreign_key "wine_batch_split_vessels", "vessels"
  add_foreign_key "wine_batch_split_vessels", "wine_batch_split_batches"
  add_foreign_key "wine_batch_splits", "users"
  add_foreign_key "wine_batch_splits", "wine_batches", column: "source_wine_batch_id"
  add_foreign_key "wine_batches", "teams"
  add_foreign_key "wine_batches", "wine_profiles"
  add_foreign_key "wine_profiles", "teams"
  add_foreign_key "work_order_attachments", "work_orders"
  add_foreign_key "work_order_transfer_details", "work_orders"
  add_foreign_key "work_order_transfer_vessels", "vessels"
  add_foreign_key "work_order_transfer_vessels", "wine_batches"
  add_foreign_key "work_order_transfer_vessels", "work_orders"
  add_foreign_key "work_order_wine_batches", "wine_batches"
  add_foreign_key "work_order_wine_batches", "work_orders"
  add_foreign_key "work_orders", "teams"
  add_foreign_key "work_orders", "users", column: "assignee_id"
  add_foreign_key "work_orders", "users", column: "completer_id"
  add_foreign_key "work_orders", "users", column: "creator_id"
end
