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

ActiveRecord::Schema[8.1].define(version: 2026_12_27_000100) do
  create_table "audit_events", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "workspace_id", null: false
    t.bigint "matter_id", null: false
    t.bigint "actor_id", null: false
    t.bigint "time_entry_id"
    t.bigint "review_id"
    t.string "event_type", null: false
    t.string "reason", limit: 500
    t.bigint "before_cents", null: false
    t.bigint "after_cents", null: false
    t.json "related_review_ids", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_audit_events_on_actor_id"
    t.index ["matter_id"], name: "index_audit_events_on_matter_id"
    t.index ["review_id"], name: "index_audit_events_on_review_id"
    t.index ["time_entry_id"], name: "index_audit_events_on_time_entry_id"
    t.index ["workspace_id"], name: "index_audit_events_on_workspace_id"
  end

  create_table "clio_connections", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "workspace_id", null: false
    t.bigint "reviewer_id", null: false
    t.string "region", null: false
    t.string "mapping", null: false
    t.text "credentials"
    t.datetime "requested_at"
    t.datetime "synced_at"
    t.datetime "next_sync_at"
    t.string "last_error"
    t.string "callback_key"
    t.bigint "webhook_id"
    t.text "hook_secret"
    t.datetime "hook_expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["callback_key"], name: "index_clio_connections_on_callback_key", unique: true
    t.index ["reviewer_id"], name: "index_clio_connections_on_reviewer_id"
    t.index ["workspace_id"], name: "index_clio_connections_on_workspace_id", unique: true
  end

  create_table "imported_activities", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "workspace_id", null: false
    t.bigint "matter_id", null: false
    t.bigint "timekeeper_id", null: false
    t.bigint "imported_by_id", null: false
    t.bigint "time_entry_id"
    t.string "source", null: false
    t.string "external_id", null: false
    t.json "original", null: false
    t.json "latest", null: false
    t.datetime "last_seen_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "missing_since"
    t.index ["imported_by_id"], name: "index_imported_activities_on_imported_by_id"
    t.index ["matter_id"], name: "index_imported_activities_on_matter_id"
    t.index ["time_entry_id"], name: "index_imported_activities_on_time_entry_id", unique: true
    t.index ["timekeeper_id"], name: "index_imported_activities_on_timekeeper_id"
    t.index ["workspace_id", "source", "external_id"], name: "idx_on_workspace_id_source_external_id_62d5f3a723", unique: true
    t.index ["workspace_id"], name: "index_imported_activities_on_workspace_id"
  end

  create_table "invoice_exports", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "invoice_id", null: false
    t.integer "version", null: false
    t.string "memo", limit: 240, null: false
    t.binary "document", size: :medium
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["completed_at"], name: "index_invoice_exports_on_completed_at"
    t.index ["invoice_id", "version"], name: "index_invoice_exports_on_invoice_id_and_version", unique: true
    t.index ["invoice_id"], name: "index_invoice_exports_on_invoice_id"
  end

  create_table "invoices", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "matter_id", null: false
    t.bigint "reviewer_id", null: false
    t.json "snapshot", null: false
    t.string "memo", limit: 240, default: "", null: false
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["matter_id"], name: "index_invoices_on_matter_id"
    t.index ["reviewer_id"], name: "index_invoices_on_reviewer_id"
  end

  create_table "matters", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "workspace_id", null: false
    t.string "reference", null: false
    t.string "client", null: false
    t.string "name", null: false
    t.string "currency", limit: 3, null: false
    t.integer "hourly_rate_cents", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id", "reference"], name: "index_matters_on_workspace_id_and_reference", unique: true
    t.index ["workspace_id"], name: "index_matters_on_workspace_id"
    t.check_constraint "`hourly_rate_cents` > 0", name: "positive_rate"
  end

  create_table "memberships", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "workspace_id", null: false
    t.string "name", null: false
    t.string "role", null: false
    t.string "demo_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["demo_key"], name: "index_memberships_on_demo_key", unique: true
    t.index ["workspace_id"], name: "index_memberships_on_workspace_id"
    t.check_constraint "`role` in (_utf8mb4'timekeeper',_utf8mb4'reviewer')", name: "valid_membership_role"
  end

  create_table "reservations", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "invoice_id", null: false
    t.bigint "time_entry_id"
    t.index ["invoice_id"], name: "index_reservations_on_invoice_id"
    t.index ["time_entry_id"], name: "index_reservations_on_time_entry_id", unique: true
  end

  create_table "reviews", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "workspace_id", null: false
    t.bigint "matter_id", null: false
    t.bigint "first_entry_id", null: false
    t.bigint "second_entry_id", null: false
    t.bigint "target_entry_id"
    t.bigint "reviewer_id"
    t.string "reason", null: false
    t.string "status", default: "pending", null: false
    t.string "decision_reason", limit: 500
    t.datetime "decided_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "model_evidence"
    t.string "feedback", limit: 12
    t.index ["first_entry_id", "second_entry_id"], name: "index_reviews_on_first_entry_id_and_second_entry_id", unique: true
    t.index ["first_entry_id"], name: "index_reviews_on_first_entry_id"
    t.index ["matter_id", "status"], name: "index_reviews_on_matter_id_and_status"
    t.index ["matter_id"], name: "index_reviews_on_matter_id"
    t.index ["reviewer_id"], name: "index_reviews_on_reviewer_id"
    t.index ["second_entry_id"], name: "index_reviews_on_second_entry_id"
    t.index ["target_entry_id"], name: "index_reviews_on_target_entry_id"
    t.index ["workspace_id"], name: "index_reviews_on_workspace_id"
    t.check_constraint "(`feedback` is null) or ((`model_evidence` is not null) and (`feedback` in (_utf8mb4'duplicate',_utf8mb4'distinct')))", name: "model_feedback_label"
    t.check_constraint "(`target_entry_id` is null) or (`target_entry_id` in (`first_entry_id`,`second_entry_id`))", name: "target_in_pair"
    t.check_constraint "`first_entry_id` < `second_entry_id`", name: "ordered_pair"
    t.check_constraint "`status` in (_utf8mb4'pending',_utf8mb4'keep_both',_utf8mb4'exclude',_utf8mb4'superseded')", name: "review_status"
  end

  create_table "time_entries", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "workspace_id", null: false
    t.bigint "matter_id", null: false
    t.bigint "timekeeper_id", null: false
    t.string "client_entry_id", limit: 36, null: false
    t.datetime "started_at", precision: nil, null: false
    t.datetime "ended_at", precision: nil, null: false
    t.string "note", limit: 500, null: false
    t.integer "hourly_rate_cents", null: false
    t.bigint "amount_cents", null: false
    t.boolean "included", default: true, null: false
    t.integer "lock_version", default: 0, null: false
    t.string "sample_key", limit: 1
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["matter_id", "timekeeper_id", "started_at", "ended_at", "included"], name: "matching_interval"
    t.index ["matter_id"], name: "index_time_entries_on_matter_id"
    t.index ["timekeeper_id"], name: "index_time_entries_on_timekeeper_id"
    t.index ["workspace_id", "started_at", "id"], name: "billing_chronology"
    t.index ["workspace_id", "timekeeper_id", "client_entry_id"], name: "entry_operation", unique: true
    t.index ["workspace_id"], name: "index_time_entries_on_workspace_id"
    t.check_constraint "(`amount_cents` >= 0) and (`hourly_rate_cents` > 0)", name: "valid_line_amount"
    t.check_constraint "`ended_at` > `started_at`", name: "positive_duration"
  end

  create_table "workspaces", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_workspaces_on_slug", unique: true
  end

  add_foreign_key "audit_events", "matters"
  add_foreign_key "audit_events", "memberships", column: "actor_id"
  add_foreign_key "audit_events", "reviews"
  add_foreign_key "audit_events", "time_entries"
  add_foreign_key "audit_events", "workspaces"
  add_foreign_key "clio_connections", "memberships", column: "reviewer_id"
  add_foreign_key "clio_connections", "workspaces"
  add_foreign_key "imported_activities", "matters"
  add_foreign_key "imported_activities", "memberships", column: "imported_by_id"
  add_foreign_key "imported_activities", "memberships", column: "timekeeper_id"
  add_foreign_key "imported_activities", "time_entries"
  add_foreign_key "imported_activities", "workspaces"
  add_foreign_key "invoice_exports", "invoices"
  add_foreign_key "invoices", "matters"
  add_foreign_key "invoices", "memberships", column: "reviewer_id"
  add_foreign_key "matters", "workspaces"
  add_foreign_key "memberships", "workspaces"
  add_foreign_key "reservations", "invoices"
  add_foreign_key "reservations", "time_entries", on_delete: :nullify
  add_foreign_key "reviews", "matters"
  add_foreign_key "reviews", "memberships", column: "reviewer_id"
  add_foreign_key "reviews", "time_entries", column: "first_entry_id"
  add_foreign_key "reviews", "time_entries", column: "second_entry_id"
  add_foreign_key "reviews", "time_entries", column: "target_entry_id"
  add_foreign_key "reviews", "workspaces"
  add_foreign_key "time_entries", "matters"
  add_foreign_key "time_entries", "memberships", column: "timekeeper_id"
  add_foreign_key "time_entries", "workspaces"
end
