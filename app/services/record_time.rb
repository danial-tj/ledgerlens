class RecordTime
  Result = Data.define(:entry, :review_ids, :created)
  MATCH_REASON = "Same timekeeper, start time and end time on this matter."

  def self.call(actor, data, sample_key: nil, recorded_by: actor)
    LedgerError.require_role!(actor.timekeeper?)
    payload = Submission.entry(data)
    LedgerError.require_role!(actor.workspace_id == recorded_by.workspace_id)
    workspace = actor.workspace
    operations = workspace.time_entries.where(timekeeper_id: actor.id, client_entry_id: payload[:client_entry_id])

    begin
      Matter.transaction do
        matter = workspace.matters.lock.find(payload[:matter_id])
        if (saved = operations.first)
          replay(saved, payload)
        else
          if sample_key
            DemoScenario.verify!(actor, matter, sample_key, payload)
          end
          insert(actor, matter, payload, sample_key, recorded_by)
        end
      end
    rescue ActiveRecord::RecordNotUnique
      # Same UUID submitted against different matters can bypass the shared row lock.
      # The losing transaction must end before reading the winner's committed version.
      saved = operations.first
      raise unless saved

      replay(saved, payload)
    end
  end

  def self.replay(saved, payload)
    unless payload.all? { |field, value| saved[field] == value }
      raise LedgerError.new("uuid_conflict", "This ID was already saved with different details.", 409)
    end
    Result.new(saved, [], false)
  end

  def self.insert(actor, matter, payload, sample_key, recorded_by)
    before = matter.total_cents
    seconds = payload[:ended_at].to_i - payload[:started_at].to_i
    rate = matter.hourly_rate_cents
    entry = matter.time_entries.create!(payload.merge(
      timekeeper: actor, workspace_id: actor.workspace_id, sample_key: sample_key,
      hourly_rate_cents: rate, amount_cents: TimeEntry.line_amount(rate, seconds)
    ))

    others = matter.time_entries.where(included: true, timekeeper_id: actor.id,
      started_at: entry.started_at, ended_at: entry.ended_at).where.not(id: entry.id)

    review_ids = others.order(:id).pluck(:id).map do |other_id|
      first, second = [other_id, entry.id].minmax
      matter.reviews.create!(workspace_id: actor.workspace_id, first_entry_id: first,
        second_entry_id: second, reason: MATCH_REASON).id
    end

    AuditEvent.create!(actor: recorded_by, workspace_id: actor.workspace_id, matter: matter,
      time_entry: entry, event_type: "entry_created", related_review_ids: review_ids,
      before_cents: before, after_cents: before + entry.amount_cents)
    Result.new(entry, review_ids, true)
  end

  private_class_method :insert, :replay
end
