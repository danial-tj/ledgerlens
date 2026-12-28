class AddHistoryAndClio < ActiveRecord::Migration[8.1]
  def change
    add_index :time_entries, [:workspace_id, :started_at, :id], name: "billing_chronology"
    add_column :imported_activities, :missing_since, :datetime
    create_table :clio_connections do |t|
      t.references :workspace, null: false, foreign_key: true, index: { unique: true }
      t.references :reviewer, null: false, foreign_key: { to_table: :memberships }
      t.string :region, null: false
      t.string :mapping, null: false
      t.text :credentials
      t.datetime :requested_at
      t.datetime :synced_at
      t.datetime :next_sync_at
      t.string :last_error
      t.string :callback_key, index: { unique: true }
      t.bigint :webhook_id
      t.text :hook_secret
      t.datetime :hook_expires_at
      t.timestamps
    end
  end
end
