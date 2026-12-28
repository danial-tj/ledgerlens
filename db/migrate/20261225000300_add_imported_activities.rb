class AddImportedActivities < ActiveRecord::Migration[8.1]
  def change
    create_table :imported_activities do |t|
      t.references :workspace, null: false, foreign_key: true
      t.references :matter, null: false, foreign_key: true
      t.references :timekeeper, null: false, foreign_key: { to_table: :memberships }
      t.references :imported_by, null: false, foreign_key: { to_table: :memberships }
      t.references :time_entry, foreign_key: true, index: { unique: true }
      t.string :source, null: false
      t.string :external_id, null: false
      t.json :original, null: false
      t.json :latest, null: false
      t.datetime :last_seen_at, null: false
      t.index [:workspace_id, :source, :external_id], unique: true
      t.timestamps
    end
  end
end
