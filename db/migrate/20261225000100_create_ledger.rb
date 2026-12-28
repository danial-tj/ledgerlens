class CreateLedger < ActiveRecord::Migration[8.1]
  def change
    create_table :workspaces do |t|
      t.string :name, null: false
      t.string :slug, null: false, index: { unique: true }
      t.timestamps
    end

    create_table :memberships do |t|
      t.references :workspace, null: false, foreign_key: true
      t.string :name, null: false
      t.string :role, null: false
      t.string :demo_key, index: { unique: true }
      t.check_constraint "role IN ('timekeeper', 'reviewer')", name: "valid_membership_role"
      t.timestamps
    end

    create_table :matters do |t|
      t.references :workspace, null: false, foreign_key: true
      t.string :reference, null: false
      t.string :client, null: false
      t.string :name, null: false
      t.string :currency, limit: 3, null: false
      t.integer :hourly_rate_cents, null: false
      t.check_constraint "hourly_rate_cents > 0", name: "positive_rate"
      t.index [:workspace_id, :reference], unique: true
      t.timestamps
    end

    create_table :time_entries do |t|
      t.references :workspace, null: false, foreign_key: true
      t.references :matter, null: false, foreign_key: true
      t.references :timekeeper, null: false, foreign_key: { to_table: :memberships }
      t.string :client_entry_id, null: false, limit: 36
      t.datetime :started_at, precision: 0, null: false
      t.datetime :ended_at, precision: 0, null: false
      t.string :note, limit: 500, null: false
      t.integer :hourly_rate_cents, null: false
      t.bigint :amount_cents, null: false
      t.boolean :included, null: false, default: true
      t.integer :lock_version, null: false, default: 0
      t.string :sample_key, limit: 1
      t.index [:workspace_id, :timekeeper_id, :client_entry_id], unique: true, name: "entry_operation"
      t.index [:matter_id, :timekeeper_id, :started_at, :ended_at, :included], name: "matching_interval"
      t.check_constraint "ended_at > started_at", name: "positive_duration"
      t.check_constraint "amount_cents >= 0 AND hourly_rate_cents > 0", name: "valid_line_amount"
      t.timestamps
    end

    create_table :reviews do |t|
      t.references :workspace, null: false, foreign_key: true
      t.references :matter, null: false, foreign_key: true
      t.references :first_entry, null: false, foreign_key: { to_table: :time_entries }
      t.references :second_entry, null: false, foreign_key: { to_table: :time_entries }
      t.references :target_entry, foreign_key: { to_table: :time_entries }
      t.references :reviewer, foreign_key: { to_table: :memberships }
      t.string :reason, null: false
      t.string :status, null: false, default: "pending"
      t.string :decision_reason, limit: 500
      t.datetime :decided_at
      t.index [:first_entry_id, :second_entry_id], unique: true
      t.index [:matter_id, :status]
      t.check_constraint "first_entry_id < second_entry_id", name: "ordered_pair"
      t.check_constraint "status IN ('pending','keep_both','exclude','superseded')", name: "review_status"
      t.check_constraint "target_entry_id IS NULL OR target_entry_id IN (first_entry_id, second_entry_id)", name: "target_in_pair"
      t.timestamps
    end

    create_table :audit_events do |t|
      t.references :workspace, null: false, foreign_key: true
      t.references :matter, null: false, foreign_key: true
      t.references :actor, null: false, foreign_key: { to_table: :memberships }
      t.references :time_entry, foreign_key: true
      t.references :review, foreign_key: true
      t.string :event_type, null: false
      t.string :reason, limit: 500
      t.bigint :before_cents, null: false
      t.bigint :after_cents, null: false
      t.json :related_review_ids, null: false
      t.timestamps
    end
  end
end
