# These are normalized local fixtures, not a live vendor payload.
class FixtureImport
  SOURCE = "local_fixture"
  MAPPING = { "harbour" => { matter: {"case-41" => "MAT-1043"}, staff: {"person-7" => "harbour-timekeeper"} } }.freeze

  def self.rows
    JSON.parse(Rails.root.join("db/samples/activities.json").read)
  end

  def self.call(actor, rows = self.rows)
    LedgerError.require_role!(Rails.env.local? && actor.reviewer?)
    workspace = actor.workspace
    mapping = MAPPING[workspace.slug]
    raise ActiveRecord::RecordNotFound unless mapping

    rows.map do |row|
      ref = mapping[:matter][row["matter"]]
      key = mapping[:staff][row["staff"]]
      raise ActiveRecord::RecordNotFound unless ref && key
      staff = workspace.memberships.find_by!(demo_key: key, role: "timekeeper")
      Matter.transaction do
        matter = workspace.matters.lock.find_by!(reference: ref)
        relation = ImportedActivity.where(workspace: workspace, source: SOURCE, external_id: row.fetch("activity"))
        record = relation.first
        if record
          record.update!(latest: row, last_seen_at: Time.current)
        else
          entry = if row["start"] && row["end"]
            RecordTime.call(staff, { client_entry_id: SecureRandom.uuid, matter_id: matter.id,
              started_at: row["start"], ended_at: row["end"], note: row.fetch("note") }, recorded_by: actor).entry
          end
          record = relation.create!(matter: matter, imported_by: actor, timekeeper: staff,
            original: row, latest: row, last_seen_at: Time.current, time_entry: entry)
        end
        record
      end
    end
  end
end
