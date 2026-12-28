class FreezeInvoices < ActiveRecord::Migration[8.1]
  def change
    create_table :invoices do |t|
      t.references :matter, null: false, foreign_key: true
      t.references :reviewer, null: false, foreign_key: { to_table: :memberships }
      t.json :snapshot, null: false
      t.string :memo, limit: 240, null: false, default: ""
      t.integer :lock_version, null: false, default: 0
      t.timestamps
    end

    create_table :reservations do |t|
      t.references :invoice, null: false, foreign_key: true
      # Demo resets may retire A/B/C. The invoice snapshot retains their original IDs.
      t.references :time_entry, index: { unique: true }, foreign_key: { on_delete: :nullify }
    end

    create_table :invoice_exports do |t|
      t.references :invoice, null: false, foreign_key: true
      t.integer :version, null: false
      t.string :memo, limit: 240, null: false
      t.binary :document, limit: 16.megabytes - 1
      t.datetime :completed_at
      t.timestamps
      t.index [:invoice_id, :version], unique: true
      t.index :completed_at
    end
  end
end
