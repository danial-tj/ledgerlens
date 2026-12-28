module Clio
  class Reconcile
    EXAMPLE = "clio_example"

    def self.example!(reviewer)
      rows = JSON.parse(Rails.root.join("db/samples/clio.json").read).fetch("data")
      apply!(reviewer, EXAMPLE, rows, "41", "7", Time.current)
    end

    def self.call(connection, client: Client.new)
      client.settings.check!(connection)
      reviewer = connection.reviewer
      LedgerError.require_role!(Settings.authorized?(reviewer) && reviewer.workspace_id == connection.workspace_id)
      started = Time.current
      rows = client.activities(connection)
      # The complete response must validate before an absent ID can be marked missing.
      connection.with_lock do
        return if connection.synced_at && connection.synced_at >= started
        apply!(reviewer, connection.activity_source, rows, client.settings.matter, client.settings.staff, started)
        connection.update!(synced_at: Time.current, next_sync_at: 6.hours.from_now, last_error: nil,
          requested_at: connection.requested_at&.after?(started) ? connection.requested_at : nil)
      end
    rescue Error => e
      connection.update!(last_error: e.message, next_sync_at: 15.minutes.from_now)
      raise
    end

    def self.apply!(reviewer, source, rows, matter_id, staff_id, started)
      LedgerError.require_role!(Settings.authorized?(reviewer))
      snapshots = rows.map { |row| snapshot(row, matter_id, staff_id) }
      ids = snapshots.map { |r| r.fetch("activity") }
      raise Error, "Clio returned a repeated activity. Refresh the import." if ids.uniq.size != ids.size
      workspace = reviewer.workspace
      staff = workspace.memberships.timekeeper.find_by!(demo_key: "harbour-timekeeper")
      Matter.transaction do
        matter = workspace.matters.lock.find_by!(reference: "MAT-1043")
        scope = ImportedActivity.where(workspace: workspace, source: source, matter: matter)
        saved = scope.index_by(&:external_id)
        snapshots.each do |row|
          id = row.fetch("activity")
          activity = saved.delete(id) || scope.new(external_id: id, timekeeper: staff, imported_by: reviewer, original: row)
          activity.update!(latest: row, last_seen_at: started, missing_since: nil)
        end
        scope.where(id: saved.values.map(&:id), missing_since: nil).update_all(missing_since: started)
      end
      snapshots.size
    end

    # Clio Manage gives a calendar date and duration. created_at and updated_at
    # describe changes to the record and cannot locate the work on a timeline.
    def self.snapshot(row, matter_id, staff_id)
      unless row.is_a?(Hash) && row["type"] == "TimeEntry" && row["id"].is_a?(Integer) && row["id"].positive? &&
          row.dig("matter", "id").to_s == matter_id && row.dig("user", "id").to_s == staff_id
        raise Error, "Clio returned an activity outside this mapping."
      end
      unless [true, false, nil].include?(row["quantity_redacted"]) &&
          (row["note"].nil? || row["note"].is_a?(String)) && row["date"].is_a?(String)
        raise Error, "Clio returned invalid time entry details."
      end
      date = Date.iso8601(row.fetch("date"))
      quantity = row["quantity_redacted"] ? nil : row.fetch("quantity")
      unless date.iso8601 == row["date"] && (row["quantity_redacted"] || (quantity.is_a?(Numeric) && quantity.finite? && quantity >= 0))
        raise Error, "Unexpected Clio date or duration."
      end
      { "activity" => row.fetch("id").to_s, "matter" => matter_id, "staff" => staff_id,
        "note" => row["note"].presence || "No description", "date" => date.iso8601, "seconds" => quantity,
        "updated_at" => row["updated_at"] }
    rescue KeyError, TypeError, Date::Error
      raise Error, "Clio returned incomplete time entry details."
    end
    private_class_method :snapshot, :apply!
  end
end
